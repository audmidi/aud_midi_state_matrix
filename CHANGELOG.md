# Changelog

## 1.2.1 - 2026-12-30

### Changed

- Bring the index up to date

## 1.2.0 - 2026-12-30

### Changed

- Give MidiNoteMatrix the time of an event
- Add midiInTimed and midiOutTimed for messages with a time
- Leave no Note On that was sent ahead without a Note Off
- Take a time in release, releaseChannel, releaseAll and setMuted

## 1.1.0 - 2026-12-05

### Added

- Add the blog post of muting channels

### Changed

- Upgrade the SDK, the dependencies and the DNA
- Mute channels of the MIDI note matrix
- Describe muting in the German README

## 1.0.0 - 2026-11-14

### Changed

- Upgrade the dependencies
- Require Flutter 3.50 and Dart 3.14, build the DNA

## 0.1.1 - 2026-10-28

### Changed

- Rebuild the DNA and document the repo

- Add the blog post of this change, in English and German

- Bring the README to the README template, in English and German

## 0.1.0 - 2026-10-27

### Added

- Add the initial version
- Add MidiNoteMatrix and MidiControllerMatrix
- MidiNoteMatrix: velocity slots per channel and note, midiOut callback, retrigger per channel, active notes as MidiKey
- MidiControllerMatrix: last value of every controller per channel, entries as MidiControlChange, pass-through to midiOut
- Example, README in English and German, index.jsonc

### Changed

- Cap the slots of a cell and release stuck notes
- MidiNoteMatrix grows a cell up to maxSlots (default 10); a full cell takes the newest velocity into the slot filled last
- release and releaseChannel end held notes on request
- All Sound Off, All Notes Off and the mode messages that imply it release the held notes of their channel and pass through
- README and index.jsonc describe the cap and the release paths
- Upgrade the DNA and add the blog post
