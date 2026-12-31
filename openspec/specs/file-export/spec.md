# file-export Specification

## Purpose
Lets a person keep a file from a machine on the phone, in a folder they choose,
under the name the machine gave it, and hand that file to other apps with its
real type.

## Requirements

### Requirement: Save a file into a folder the person picks

The file viewer SHALL offer `Save to phone…` for any file whose size the app
knows. Choosing it SHALL open Android's own document picker with the file's own
name and type filled in, starting in Downloads. The file SHALL be written only
into the folder the person picks in that picker; the app SHALL NOT write into a
folder the person did not pick.

#### Scenario: Saving a video into a chosen folder

- **WHEN** the person opens `File options` on a video and taps `Save to phone…`
- **THEN** the system document picker opens with the video's name, starting at Downloads
- **AND** after the person confirms a folder, the video is written there under its machine name and the app confirms the save

#### Scenario: The person dismisses the picker

- **WHEN** the person closes the document picker without confirming
- **THEN** nothing is written into their storage and the app says nothing

#### Scenario: The file's size is not known

- **WHEN** the viewer cannot tell the file's size
- **THEN** `Save to phone…` stays in the sheet, dimmed, with the reason it cannot be used

### Requirement: The copy is made before the picker opens

The app SHALL copy the file to the phone before it opens the document picker, and
SHALL show that copy's progress. A copy of the same file (same path, size and
modification time) that is already on the phone SHALL be reused instead of made
again. If the copy fails or the person cancels it, the picker SHALL NOT open and
the app SHALL say why.

#### Scenario: One copy, then the picker

- **WHEN** the person taps `Save to phone…` for a file that is not yet on the phone
- **THEN** the sheet shows the bytes being copied
- **AND** the document picker opens only once the copy is complete

#### Scenario: The same file is saved again

- **WHEN** the person saves a file whose copy is already staged and unchanged
- **THEN** no second copy is read from the machine and the picker opens at once

#### Scenario: The copy fails

- **WHEN** the copy fails or is cancelled
- **THEN** the document picker does not open and the app says what happened

### Requirement: A shared or saved file keeps its name and type

The app SHALL hand a file to the share sheet and to the document picker under the
name it has on the machine, with a type derived from that name; a name with no
extension the app recognises SHALL be handed over as `application/octet-stream`.
The bytes SHALL be the file's own, unchanged.

#### Scenario: A PDF is shared

- **WHEN** the person shares a `.pdf` file
- **THEN** the share sheet receives it named as on the machine with type `application/pdf`

#### Scenario: A file type the app does not know

- **WHEN** the person shares a file whose extension is unknown or absent
- **THEN** the share sheet receives it with type `application/octet-stream`

### Requirement: A destination the phone cannot write is reported, never claimed

When the picked destination cannot be written, the app SHALL say what happened in
words the person can act on: no space, no file manager to ask, or a file that is
no longer the one copied. It SHALL NOT report the file as saved, SHALL NOT leave
half a file behind as if it were whole, and SHALL keep the staged copy so another
try costs no download.

#### Scenario: Out of space while writing

- **WHEN** the phone runs out of space while the file is written to the picked folder
- **THEN** the app says the phone is out of space, the partial file is removed and nothing is reported as saved

#### Scenario: The phone has no file manager

- **WHEN** the phone cannot show a document picker
- **THEN** the app says so and the staged copy stays for another try
