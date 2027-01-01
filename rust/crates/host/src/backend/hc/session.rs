//! The session log of an omp or Codex terminal, found the way herdr's hook would report it.
//!
//! herdr learns an agent's session from the agent itself (`pane.report_agent_session`);
//! herdr-core has no such channel, so the phone would see a bare pane and could not
//! offer its chat. Both agents keep their session file open for writing, so the open
//! files of the foreground process name it:
//!
//! - omp: `<agent dir>/sessions/<cwd folder>/<time>_<id>.jsonl`. Files of subagents sit
//!   one folder deeper (`<time>_<id>/<Name>.jsonl`) and are not the pane's chat.
//! - Codex: `<codex home>/sessions/YYYY/MM/DD/rollout-<time>-<id>.jsonl`.
//!
//! Linux reads `/proc/<pid>/fd`; macOS, which has no `/proc`, asks `lsof`.

use serde_json::{json, Value};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

/// The `source` of a session this host found, as herdr's own hooks name theirs.
const SOURCE: &str = "herdr-mobile";

/// How soon `lsof` may be asked again about one terminal: it takes tens of
/// milliseconds, and the events that ask come in bursts.
const LSOF_EVERY: Duration = Duration::from_secs(3);

/// How the open files of a process are listed.
pub enum Finder {
    /// `/proc` of this machine, or a stand-in for tests.
    Procfs(PathBuf),
    /// `lsof -p`: when each terminal was last asked about.
    Lsof(HashMap<String, Instant>),
}

impl Finder {
    /// The way this machine lists a process's open files, if it has one.
    #[must_use]
    pub fn for_this_machine() -> Option<Self> {
        if Path::new("/proc/self/fd").is_dir() {
            Some(Self::Procfs(PathBuf::from("/proc")))
        } else if cfg!(target_os = "macos") {
            Some(Self::Lsof(HashMap::new()))
        } else {
            None
        }
    }

    /// The files process `pid` holds open. None: it could not be asked just now.
    fn open_files(&mut self, address: &str, pid: u64) -> Option<Vec<PathBuf>> {
        match self {
            Self::Procfs(root) => {
                let fds = std::fs::read_dir(root.join(pid.to_string()).join("fd")).ok()?;
                Some(
                    fds.filter_map(Result::ok)
                        .filter_map(|fd| std::fs::read_link(fd.path()).ok())
                        .collect(),
                )
            }
            Self::Lsof(asked) => {
                let now = Instant::now();
                if asked
                    .get(address)
                    .is_some_and(|at| now.duration_since(*at) < LSOF_EVERY)
                {
                    return None;
                }
                asked.insert(address.to_string(), now);
                Some(parse_lsof(&run_lsof(pid)?))
            }
        }
    }
}

/// The longest `lsof` is waited for: the core's events wait behind it.
const LSOF_DEADLINE: Duration = Duration::from_secs(2);

/// Whether a map was written by this run of the agent: newer than a small
/// slack after both the pane's creation and the foreground process's start.
///
/// The pane matters because a tty number is reused once the pane is gone; the
/// process, because an agent restarted in the same pane keeps the pane's tty
/// and the map from the run before it names the previous conversation.
fn fresh(map: &Path, record: &Value) -> bool {
    let Some(at) = written_ms(map) else {
        return false;
    };
    let created = record["created_ms"].as_u64().unwrap_or(0);
    let started = record["foreground"]["pid"]
        .as_u64()
        .and_then(started_ms)
        .unwrap_or(0);
    at + 2_000 >= created.max(started)
}

/// When foreground process `pid` started, in milliseconds since the epoch.
/// None when it cannot be asked (already gone): the pane's creation stands.
///
/// macOS keeps no `/proc`, and its `ps` has no `etimes`; `etime` (seconds, or
/// `D-HH:MM:SS` after a day) is one number to subtract rather than a date to
/// parse. Its truncation to whole seconds is inside [`fresh`]'s slack.
fn started_ms(pid: u64) -> Option<u64> {
    let out = Command::new("ps")
        .args(["-o", "etime=", "-p", &pid.to_string()])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    let elapsed = elapsed_seconds(&String::from_utf8_lossy(&out.stdout))?;
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_millis();
    u64::try_from(now)
        .ok()?
        .checked_sub(elapsed.saturating_mul(1_000))
}

/// `MM:SS`, `HH:MM:SS`, or `D-HH:MM:SS` (what `ps -o etime` prints) in seconds.
fn elapsed_seconds(text: &str) -> Option<u64> {
    let text = text.trim();
    let (days, rest) = match text.split_once('-') {
        Some((days, rest)) => (days.parse::<u64>().ok()?, rest),
        None => (0, text),
    };
    let parts: Vec<u64> = rest
        .split(':')
        .map(|p| p.trim().parse::<u64>().ok())
        .collect::<Option<Vec<u64>>>()?;
    let (hours, minutes, seconds) = match parts.as_slice() {
        [m, s] => (0, *m, *s),
        [h, m, s] => (*h, *m, *s),
        _ => return None,
    };
    Some(days * 86_400 + hours * 3_600 + minutes * 60 + seconds)
}

/// `time` in milliseconds since the epoch (the tests' clock).
#[cfg(test)]
fn millis(time: std::time::SystemTime) -> u64 {
    u64::try_from(
        time.duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_millis()),
    )
    .unwrap_or(0)
}

/// When a file was last written, in milliseconds since the epoch.
fn written_ms(path: &Path) -> Option<u64> {
    let at = path
        .metadata()
        .ok()?
        .modified()
        .ok()?
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?;
    u64::try_from(at.as_millis()).ok()
}

/// The file called as `log` inside one folder of `root` (`sessions/<folder>/…`),
/// when it is there. Bounded: a machine keeps a folder per project, not thousands.
fn same_name_beside(root: &Path, log: &Path) -> Option<PathBuf> {
    let name = log.file_name()?;
    let dirs = std::fs::read_dir(root).ok()?.take(512);
    for entry in dirs.flatten() {
        let candidate = entry.path().join(name);
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    None
}

/// Whether a terminal's foreground runs an agent this host can follow.
pub fn is_agent(foreground: &Value) -> bool {
    Agent::of(foreground).is_some()
}

/// What `/dev/` leaves of a terminal device: `ttys019` (macOS) or `pts/3`
/// (Linux). Another `/dev/` entry (a null, a random device) names no terminal.
fn tty_name(path: &Path) -> Option<String> {
    let after = path.strip_prefix("/dev/").ok()?.to_str()?;
    let first = after.split('/').next().unwrap_or("");
    (first.starts_with("ttys") || first == "pts").then(|| after.to_string())
}

/// What `lsof -Fn -p <pid>` prints, or None when it is missing, fails or is too slow
/// (it is then killed: it is a process this started).
fn run_lsof(pid: u64) -> Option<String> {
    let mut child = Command::new("lsof")
        .args(["-nP", "-Fn", "-p", &pid.to_string()])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let mut stdout = child.stdout.take()?;
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let mut out = Vec::new();
        let _ = std::io::Read::read_to_end(&mut stdout, &mut out);
        let _ = tx.send(out);
    });
    let out = rx.recv_timeout(LSOF_DEADLINE);
    if out.is_err() {
        let _ = child.kill();
    }
    let _ = child.wait();
    Some(String::from_utf8_lossy(&out.ok()?).into_owned())
}

/// The file names of `lsof -Fn` output: one `n<path>` line each.
fn parse_lsof(out: &str) -> Vec<PathBuf> {
    out.lines()
        .filter_map(|l| l.strip_prefix('n'))
        .map(PathBuf::from)
        .collect()
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Agent {
    Omp,
    Codex,
}

impl Agent {
    fn name(self) -> &'static str {
        match self {
            Self::Omp => "omp",
            Self::Codex => "codex",
        }
    }

    /// Which of these agents the foreground program of a terminal is.
    fn of(foreground: &Value) -> Option<Self> {
        let base = |s: &str| s.rsplit('/').next().unwrap_or(s).to_string();
        [foreground["name"].as_str(), foreground["argv"][0].as_str()]
            .into_iter()
            .flatten()
            .find_map(|s| match base(s).as_str() {
                "omp" => Some(Self::Omp),
                "codex" => Some(Self::Codex),
                _ => None,
            })
    }

    /// The session this agent wrote where it can be read without its file being
    /// open. omp keeps its log closed between turns, so a resting omp's open
    /// files name none; it writes the log's path to
    /// `<agent dir>/terminal-sessions/<tty>` (cwd, then the log) while its
    /// session lives, which is the chat even when it is idle. Codex keeps no
    /// such map.
    fn from_tty(self, files: &[PathBuf], home: &Path, record: &Value) -> Option<PathBuf> {
        files
            .iter()
            .filter_map(|p| tty_name(p))
            .find_map(|tty| self.from_map(&tty, home, record))
    }

    /// [`Self::from_tty`] for a tty the host already knows: a stat and a read,
    /// with no process listing at all.
    ///
    /// The map must have been written by this run: a map newer than the *pane*
    /// is not enough, because an agent restarted in the same pane reuses its
    /// tty, and the map from the run before it names the previous conversation.
    fn from_map(self, tty: &str, home: &Path, record: &Value) -> Option<PathBuf> {
        if self != Self::Omp {
            return None;
        }
        let dir = home.join(".omp/agent/terminal-sessions");
        let current = record["agent_session"]["value"].as_str();
        for key in [tty.to_string(), tty.replace('/', "")] {
            let map = dir.join(&key);
            let Ok(text) = std::fs::read_to_string(&map) else {
                continue;
            };
            // The cwd on the first line, the log on the second.
            let Some(line) = text.lines().nth(1) else {
                continue;
            };
            let log = PathBuf::from(line.trim());
            if !self.is_log(&log) {
                continue;
            }
            // The session this record already has is not news: no need to ask
            // when the run started for a map that says what we know.
            if current == log.to_str() {
                return Some(log);
            }
            if !fresh(&map, record) {
                continue;
            }
            if log.is_file() {
                return Some(log);
            }
            // omp names the folder after the cwd it resolved (macOS `/tmp` is
            // `/private/tmp`), and a map written before it settled can name one
            // folder while the file sits in the other. The file name is unique,
            // so the same name in a sibling folder is this session.
            if let Some(found) = same_name_beside(&home.join(".omp/agent/sessions"), &log) {
                return Some(found);
            }
        }
        None
    }

    /// Whether `path` is this agent's own session log (not a subagent's).
    fn is_log(self, path: &Path) -> bool {
        if !path.is_absolute() || !path.extension().is_some_and(|e| e == "jsonl") {
            return false;
        }
        let named = |p: &Path, n: &str| p.file_name().is_some_and(|f| f == n);
        let up = |n: usize| path.ancestors().nth(n);
        match self {
            // sessions/<folder>/<file>.jsonl
            Self::Omp => up(2).is_some_and(|p| named(p, "sessions")),
            // sessions/YYYY/MM/DD/rollout-*.jsonl
            Self::Codex => {
                path.file_name()
                    .and_then(|f| f.to_str())
                    .is_some_and(|f| f.starts_with("rollout-"))
                    && up(4).is_some_and(|p| named(p, "sessions"))
            }
        }
    }
}

/// Sets or clears the `agent_session` of a terminal `record` from what its
/// foreground process holds open, else from the map the agent keeps of itself
/// ([`Agent::from_tty`]). Runs on every change of the terminal's foreground,
/// status or turn: an agent opens another file when its session changes
/// (`/new`, resume), and a terminal that runs neither has none.
///
/// A look that finds nothing leaves the session as it was: an agent that closed
/// its file between turns, or a process that could not be asked just now
/// (throttled, gone), must not blank a chat that has one. A terminal whose
/// foreground is another program has none.
///
/// Returns the tty the foreground holds (`/dev/ttys0NN`), when it could be
/// asked: the pane's terminal never changes, so the caller keeps it and a
/// [`link_map`] afterwards costs no process listing at all.
pub fn link(record: &mut Value, finder: &mut Finder, home: &Path) -> Option<String> {
    let address = record["address"].as_str().unwrap_or("").to_string();
    let Some((agent, pid)) =
        Agent::of(&record["foreground"]).zip(record["foreground"]["pid"].as_u64())
    else {
        set_session(record, None);
        return None;
    };
    let Some(files) = finder.open_files(&address, pid) else {
        return None;
    };
    let tty = tty_of(&files);
    // A Codex subagent has a rollout file of its own, named later than the
    // main session's: the earliest is the chat. omp's newest is the live one.
    let logs = files.iter().filter(|p| agent.is_log(p));
    let open = match agent {
        Agent::Omp => logs.max(),
        Agent::Codex => logs.min(),
    };
    if let Some(path) = open
        .cloned()
        .or_else(|| agent.from_tty(&files, home, record))
    {
        set_session(record, Some((agent, &path)));
    }
    tty
}

/// Looks for the session again at a tty the host already knows ([`link`]).
///
/// For the beat: reading the agent's own map is a stat and a read, so a chat
/// whose agent rotated its session while the pane rested (`/clear`, a restarted
/// agent) is followed within the beat instead of waiting for an event that a
/// rested agent never sends. A map that names nothing this run wrote keeps the
/// session, like [`link`] does.
pub fn link_map(record: &mut Value, home: &Path, tty: &str) {
    let Some(agent) = Agent::of(&record["foreground"]) else {
        return;
    };
    if let Some(path) = agent.from_map(tty, home, record) {
        set_session(record, Some((agent, &path)));
    }
}

/// The terminal device among a process's open files (`ttys019`, `pts/3`).
fn tty_of(files: &[PathBuf]) -> Option<String> {
    files.iter().find_map(|p| tty_name(p))
}

/// Writes the `agent_session` herdr's own hooks would report, or takes it away.
fn set_session(record: &mut Value, found: Option<(Agent, &Path)>) {
    let Some(record) = record.as_object_mut() else {
        return;
    };
    match found.and_then(|(agent, path)| {
        path.to_str()
            .map(|value| json!({"source": SOURCE, "agent": agent.name(), "kind": "path", "value": value}))
    }) {
        Some(s) => {
            record.insert("agent_session".into(), s);
        }
        None => {
            record.remove("agent_session");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    /// A fake `/proc` where process `pid` holds `files` open.
    fn proc_with(pid: u64, files: &[&str]) -> (tempfile::TempDir, Finder) {
        let root = tempfile::tempdir().expect("tempdir");
        let fd = root.path().join(pid.to_string()).join("fd");
        std::fs::create_dir_all(&fd).expect("fd dir");
        for (i, f) in files.iter().enumerate() {
            symlink(f, fd.join(i.to_string())).expect("symlink");
        }
        let finder = Finder::Procfs(root.path().to_path_buf());
        (root, finder)
    }

    fn terminal(pid: u64, program: &str) -> Value {
        json!({"address": "t1", "foreground": {"pid": pid, "name": program, "argv": [program]}})
    }

    /// A home with no agent dir: only a test that writes one has a map to read.
    fn nowhere() -> &'static Path {
        Path::new("/nonexistent")
    }

    const OMP: &str = "/home/me/.omp/agent/sessions/--work--/2026-12-13T10-02-27-631Z_01a2.jsonl";
    const CODEX: &str =
        "/home/me/.codex/sessions/2026/12/13/rollout-2026-12-13T10-02-27-0190aa.jsonl";

    #[test]
    fn the_session_file_omp_holds_open_is_the_chat_and_a_subagents_is_not() {
        let (_root, mut finder) = proc_with(
            7,
            &[
                "/dev/null",
                "/home/me/.omp/agent/sessions/--work--/2026-12-13T10-02-27-631Z_01a2/Driver.jsonl",
                OMP,
            ],
        );
        let mut t = terminal(7, "omp");
        link(&mut t, &mut finder, nowhere());
        assert_eq!(
            t["agent_session"],
            json!({"source": "herdr-mobile", "agent": "omp", "kind": "path", "value": OMP})
        );
    }

    #[test]
    fn the_rollout_file_codex_holds_open_is_the_chat() {
        let (_root, mut finder) = proc_with(7, &[OMP, CODEX, "/home/me/.codex/log/codex-tui.log"]);
        let mut t = terminal(7, "codex");
        link(&mut t, &mut finder, nowhere());
        assert_eq!(
            t["agent_session"],
            json!({"source": "herdr-mobile", "agent": "codex", "kind": "path", "value": CODEX})
        );
    }

    #[test]
    fn a_new_session_replaces_the_old_and_a_program_that_is_neither_has_none() {
        let mut t = terminal(7, "omp");
        link(&mut t, &mut proc_with(7, &[OMP]).1, nowhere());
        let newer = "/home/me/.omp/agent/sessions/--work--/2026-12-14T09-00-00-000Z_01b3.jsonl";
        link(&mut t, &mut proc_with(7, &[newer]).1, nowhere());
        assert_eq!(t["agent_session"]["value"], newer);

        t["foreground"] = json!({"pid": 7, "name": "bash", "argv": ["bash"]});
        link(&mut t, &mut proc_with(7, &[OMP]).1, nowhere());
        assert!(t.get("agent_session").is_none());
    }

    #[test]
    fn an_agent_that_has_not_opened_a_session_yet_or_is_gone_has_none() {
        let mut t = terminal(7, "omp");
        link(&mut t, &mut proc_with(7, &["/dev/null"]).1, nowhere());
        assert!(t.get("agent_session").is_none());
        link(&mut t, &mut proc_with(8, &[OMP]).1, nowhere());
        assert!(t.get("agent_session").is_none());
    }

    #[test]
    fn an_idle_omp_is_named_by_the_map_it_writes_of_its_terminal() {
        let home = tempfile::tempdir().expect("tempdir");
        let log = home
            .path()
            .join(".omp/agent/sessions/--work--/2026-12-13T10-02-27-631Z_01a2.jsonl");
        std::fs::create_dir_all(log.parent().expect("parent")).expect("sessions dir");
        std::fs::write(&log, "{}\n").expect("log");
        let map = home.path().join(".omp/agent/terminal-sessions");
        std::fs::create_dir_all(&map).expect("map dir");
        std::fs::write(
            map.join("ttys019"),
            format!("/work\n{}\ncwdstat 1 2\n", log.display()),
        )
        .expect("map");

        // omp's log is closed between turns: only its terminal is open.
        let (_root, mut finder) = proc_with(7, &["/dev/ttys019"]);
        let mut t = terminal(7, "omp");
        link(&mut t, &mut finder, home.path());
        assert_eq!(t["agent_session"]["value"], log.to_str().expect("utf8"));
        assert_eq!(t["agent_session"]["agent"], "omp");

        // A tty that names no map entry says nothing, and a home with no map either.
        let (_root, mut finder) = proc_with(7, &["/dev/ttys404"]);
        link(&mut t, &mut finder, home.path());
        assert_eq!(t["agent_session"]["value"], log.to_str().expect("utf8"));
        assert_eq!(tty_name(Path::new("/dev/null")), None);
        assert_eq!(tty_name(Path::new("/dev/pts/3")), Some("pts/3".to_string()));
    }

    /// A map written by an earlier run on the same tty number names another
    /// session: only one written after this terminal existed is its chat.
    #[test]
    fn a_map_from_before_the_terminal_existed_is_not_its_chat() {
        let home = tempfile::tempdir().expect("tempdir");
        let log = home
            .path()
            .join(".omp/agent/sessions/-work-/2026-12-13T10-02-27-631Z_01a2.jsonl");
        std::fs::create_dir_all(log.parent().expect("parent")).expect("sessions dir");
        std::fs::write(&log, "{}\n").expect("log");
        let map = home.path().join(".omp/agent/terminal-sessions/ttys019");
        std::fs::create_dir_all(map.parent().expect("parent")).expect("map dir");
        std::fs::write(&map, format!("/work\n{}\ncwdstat 1 2\n", log.display())).expect("map");

        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .expect("clock")
            .as_millis();
        let (_root, mut finder) = proc_with(9, &["/dev/ttys019"]);
        let mut t = terminal(9, "omp");
        t["created_ms"] = json!(u64::try_from(now).expect("now") + 60_000);
        link(&mut t, &mut finder, home.path());
        assert!(
            t.get("agent_session").is_none(),
            "the map is older than the terminal, so it is another run's"
        );
    }

    /// omp names the session folder after the cwd it resolved, and a map written
    /// before it settled can name `/tmp` where the file lives under
    /// `/private/tmp`: the same file name in a sibling folder is this session.
    #[test]
    fn a_map_naming_the_wrong_session_folder_still_finds_the_log() {
        let home = tempfile::tempdir().expect("tempdir");
        let name = "2027-01-01T09-00-57-667Z_01a2d07b-17c3-7754-a167-6a444d0bfbc4.jsonl";
        let sessions = home.path().join(".omp/agent/sessions");
        std::fs::create_dir_all(sessions.join("--private-tmp--")).expect("a folder");
        std::fs::create_dir_all(sessions.join("-tmp")).expect("a folder");
        std::fs::write(sessions.join("-tmp").join(name), "{}\n").expect("log");
        let map = home.path().join(".omp/agent/terminal-sessions/ttys023");
        std::fs::create_dir_all(map.parent().expect("parent")).expect("map dir");
        std::fs::write(
            &map,
            format!(
                "/tmp\n{}\ncwdstat 1 2\n",
                sessions.join("--private-tmp--").join(name).display()
            ),
        )
        .expect("map");

        let (_root, mut finder) = proc_with(7, &["/dev/ttys023"]);
        let mut t = terminal(7, "omp");
        link(&mut t, &mut finder, home.path());
        assert_eq!(
            t["agent_session"]["value"],
            sessions.join("-tmp").join(name).to_str().expect("utf8")
        );
    }

    /// An agent restarted in the same pane keeps the pane's tty, so a map left
    /// by the run before it passes every pane-level test: the run's own start is
    /// what rules it out.
    #[test]
    fn a_map_older_than_the_run_is_not_this_sessions() {
        let home = tempfile::tempdir().expect("tempdir");
        let log = home
            .path()
            .join(".omp/agent/sessions/-work-/2026-12-13T10-02-27-631Z_01a2.jsonl");
        std::fs::create_dir_all(log.parent().expect("parent")).expect("sessions dir");
        std::fs::write(&log, "{}\n").expect("log");
        let map = home.path().join(".omp/agent/terminal-sessions/ttys019");
        std::fs::create_dir_all(map.parent().expect("parent")).expect("map dir");
        std::fs::write(&map, format!("/work\n{}\ncwdstat 1 2\n", log.display())).expect("map");

        let now = std::time::SystemTime::now();
        let before = now - std::time::Duration::from_secs(60);
        let file = std::fs::File::options()
            .write(true)
            .open(&map)
            .expect("open");
        file.set_modified(before).expect("an older map");

        // A pid that cannot be asked leaves the pane's own creation as the bound,
        // and a pane created after the map rejects it.
        let mut t = terminal(999_999_999, "omp");
        t["created_ms"] = json!(millis(now));
        assert!(!fresh(&map, &t), "the map is older than the pane");
        t["created_ms"] = json!(millis(before) - 60_000);
        assert!(fresh(&map, &t), "a map this pane's run wrote is fresh");
        // The process's own start moves the bound past the pane.
        t["foreground"]["pid"] = json!(u64::from(std::process::id()));
        assert!(
            !fresh(&map, &t),
            "this test's run started after that map was written"
        );
    }

    #[test]
    fn etime_is_read_as_seconds() {
        assert_eq!(elapsed_seconds("00:07"), Some(7));
        assert_eq!(elapsed_seconds("03:44:36"), Some(13_476));
        assert_eq!(elapsed_seconds("2-05:12:33"), Some(191_553));
        assert_eq!(elapsed_seconds(""), None);
        assert_eq!(elapsed_seconds("nonsense"), None);
    }

    #[test]
    fn started_ms_gives_when_a_live_process_began() {
        let started = started_ms(u64::from(std::process::id())).expect("this test's own process");
        // `etime` is cut down to whole seconds, so the answer can trail or lead
        // the clock by one second.
        let after = millis(std::time::SystemTime::now());
        assert!(
            started <= after + 1_000,
            "a process cannot start in the future"
        );
        assert!(
            after.saturating_sub(started) < 3_600_000,
            "this test has not been running for an hour: {started} vs {after}"
        );
        assert_eq!(started_ms(999_999_999), None, "a pid that is not there");
    }

    #[test]
    fn a_look_that_finds_no_log_keeps_the_session_it_had() {
        let mut t = terminal(7, "omp");
        link(&mut t, &mut proc_with(7, &[OMP]).1, nowhere());
        assert_eq!(t["agent_session"]["value"], OMP);
        // Between turns omp holds no log: the chat it had must not vanish.
        link(&mut t, &mut proc_with(7, &["/dev/ttys019"]).1, nowhere());
        assert_eq!(t["agent_session"]["value"], OMP);
    }

    #[test]
    fn a_terminal_that_cannot_be_asked_just_now_keeps_its_session() {
        let mut t = terminal(7, "omp");
        link(&mut t, &mut proc_with(7, &[OMP]).1, nowhere());
        let mut asked = HashMap::new();
        asked.insert("t1".to_string(), Instant::now());
        link(&mut t, &mut Finder::Lsof(asked), nowhere());
        assert_eq!(t["agent_session"]["value"], OMP);
    }

    #[test]
    fn codex_chat_is_the_main_rollout_not_a_subagents_later_one() {
        let sub = "/home/me/.codex/sessions/2026/12/13/rollout-2026-12-13T10-30-00-0190bb.jsonl";
        let (_root, mut finder) = proc_with(7, &[sub, CODEX]);
        let mut t = terminal(7, "codex");
        link(&mut t, &mut finder, nowhere());
        assert_eq!(t["agent_session"]["value"], CODEX);
    }

    #[test]
    fn lsof_output_gives_the_open_files() {
        let out = "p4242\nfcwd\nn/work\nf9\nn/home/me/.omp/agent/sessions/--work--/a_b.jsonl\nf10\nn(deleted)\n";
        assert_eq!(
            parse_lsof(out),
            [
                PathBuf::from("/work"),
                PathBuf::from("/home/me/.omp/agent/sessions/--work--/a_b.jsonl"),
                PathBuf::from("(deleted)"),
            ]
        );
        assert!(Agent::Omp.is_log(Path::new("/home/me/.omp/agent/sessions/--work--/a_b.jsonl")));
        assert!(!Agent::Omp.is_log(Path::new("(deleted)")));
    }
}
