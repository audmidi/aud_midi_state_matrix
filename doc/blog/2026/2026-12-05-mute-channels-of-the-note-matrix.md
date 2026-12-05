<!--
@license
Copyright (c) audanika

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Mute channels of the note matrix

## Motivation

- `MidiNoteMatrix` knows which notes are held on every channel. Silencing
  a channel for a while and bringing it back later was not possible
  without losing that knowledge.
- Dropping the messages of a channel in front of the matrix would leave
  its sounding notes hanging and forget the notes pressed meanwhile.
- The matrix is the place that can do it right: it ends what sounds, goes
  on counting, and restores what is still held.

## Strategy

- A mute flag per MIDI channel, read with `isMuted(channel)` and set with
  `setMuted(channel:, value:)`; no channel is muted at first.
- The matrix goes on counting the notes of a muted channel, so it always
  knows what is held, but sends none of them on.
- Changing the flag sends the Note Offs or Note Ons that bring the output
  in line with the new state.
- Every rule is a test.

## Implementation 1: muting and unmuting

- Muting sends a Note Off for every note held on the channel, in the
  order the notes became active.
- Unmuting sends a Note On for every note still held, with the velocity
  of the Note On that arrived last.
- Setting the value a channel already has sends nothing; so does muting a
  channel without held notes.
- The channel is checked with an assert, as in the other methods.

## Implementation 2: a muted channel

- Note Ons and the Note Offs of held notes are counted and not sent;
  repeated Note Ons are not retriggered.
- Notes played while the channel is muted sound when it is unmuted.
- `release`, `releaseChannel`, `releaseAll` and the channel mode messages
  free the cells of a muted channel and send no Note Off: it left when
  the channel was muted.
- Messages other than Note On and Note Off pass a muted channel as
  before, and other channels are not affected.
- A Note Off of a note that is not held is forwarded as before.

## Implementation 3: documentation

- The class comment of `MidiNoteMatrix` lists the rules of a muted
  channel.
- The README names `setMuted`; the `index.jsonc` adds the mute per
  channel to the summary and the domain.

## Open Points

- The notes of a muted channel stay in `activeNotes` and `isActive`; who
  shows held notes has to ask `isMuted` to tell them from sounding ones.
- `reset()` does not change the mute flags.
- There is no call that mutes several channels at once.
