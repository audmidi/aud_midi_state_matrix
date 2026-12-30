<!--
@license
Copyright (c) audanika

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Give the note matrix the time of an event

## Motivation

- `MidiNoteMatrix` counts the Note Ons that hold a note in the order in
  which they arrive. That is right as long as messages take effect when
  they arrive.
- The steps of a sequence are often sent ahead, each with the time at
  which it shall sound. Then a Note Off can arrive that lies before a Note
  On already sent.
- The count reached zero with that early Note Off. The later one had been
  held back, and the Note On between the two was left without an end: the
  note hung.

## Strategy

- A second entry beside the one of today: `midiInTimed` takes messages
  with a `MidiTime`, `midiOutTimed` receives them. Callers of `midiIn`
  change nothing.
- The matrix goes on counting in the order of arrival. It keeps no queue
  and needs no clock; it only makes sure that every Note On it sent gets a
  Note Off that does not lie before it.
- Every rule is a test, and a test with 500 random mixtures of three
  sources checks that nothing is left sounding.

## Implementation 1: messages with a time

- A message that passes keeps its time. The Note Off of a retriggered note
  gets the time of its Note On.
- Messages that arrive in the order of their times give what `midiIn`
  gives; a test compares both entries over 2000 random messages.
- Both entries share one implementation.

## Implementation 2: no Note On without a Note Off

- A cell remembers the latest time of the Note Ons it sent, and of the
  Note Offs it held back the one with the latest time.
- When the last Note Off lies before a Note On already sent, the Note Off
  held back follows it. When that one lies before the Note On, too, a Note
  Off at the time of the Note On takes its place.
- When the later Note On was dropped because retrigger is off, one Note
  Off is enough.

## Implementation 3: releasing and muting

- `release`, `releaseChannel`, `releaseAll` and `setMuted` take an
  optional `time` and then send to `midiOutTimed`.
- They and the channel mode messages end a Note On sent ahead at its own
  time and not at that of the Note Off held back: who releases a note
  wants silence as early as possible.

## Open Points

- Within the time messages are sent ahead, a note can end before its last
  holder lets go, or begin once more than it should. Only a queue in the
  order of time could avoid that.
- A matrix is fed through one of the two entries. What enters without a
  time knows nothing of the times of Note Ons sent before.
- A Note On sent ahead cannot be taken back; it gets its Note Off at the
  same time.
