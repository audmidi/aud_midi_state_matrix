// @license
// Copyright (c) Audanika
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:aud_midi_standard/aud_midi_standard.dart';

// #############################################################################
/// Receives messages together with the time of each one.
typedef MidiTimedMessageCallback = void Function(
  List<MidiTimedMessage> messages,
);

// #############################################################################
/// The notes that sound right now, per channel and note, with the velocity
/// of every Note On that holds them.
///
/// The matrix has [channels] × [notes] cells. Every cell holds velocity
/// slots: a Note On writes its velocity into the first free slot, a Note
/// Off frees the slot filled last, so the occupied slots are contiguous
/// from the front and their number says how many Note Ons hold the note.
/// A cell starts with [initialSlots] slots and doubles them when all are
/// taken, up to [maxSlots]. A full cell counts no further Note On: the
/// newest velocity replaces the slot filled last, so a stream of Note Ons
/// without Note Offs cannot grow the matrix.
///
/// Messages enter through [midiIn] and leave through [midiOut]:
///
/// - the first Note On of a cell is sent;
/// - a repeated Note On sends a Note Off followed by the new Note On while
///   [retriggerRepeatedNoteOns] is true for the channel, and nothing while
///   it is false;
/// - a Note Off that leaves the note held sends nothing;
/// - the last Note Off is sent as received;
/// - a Note Off of a note that is not held is forwarded unchanged, so no
///   note gets stuck behind the matrix;
/// - a Note On with velocity 0 counts as Note Off;
/// - All Sound Off (CC 120), All Notes Off (CC 123) and the mode messages
///   that imply All Notes Off (CC 124 to 127) send a Note Off for every
///   held note of their channel, free its cells and pass through after
///   the Note Offs;
/// - every other message passes through unchanged and in order, so the
///   matrix can sit in a chain in front of an output.
///
/// A channel can be muted with [setMuted]. The matrix goes on counting
/// the notes of a muted channel, so it always knows what is held, but
/// sends none of them on:
///
/// - muting a channel sends a Note Off for every note held on it;
/// - while a channel is muted, its Note Ons and the Note Offs of held
///   notes are counted and not sent;
/// - unmuting a channel sends a Note On for every note still held on it,
///   with the velocity of the Note On that arrived last;
/// - releasing a note of a muted channel frees its cell and sends
///   nothing, because its Note Off left when the channel was muted;
/// - messages other than Note On and Note Off pass through a muted
///   channel as before.
///
/// Messages that carry the time at which they take effect enter through
/// [midiInTimed] and leave through [midiOutTimed], each with its time.
/// The matrix counts them in the order they arrive, by the rules above,
/// so messages that arrive in the order of their times give the messages
/// [midiIn] gives. Messages may also arrive ahead of their time, e.g. the
/// steps of a sequence that are sent before they sound, and then a Note
/// Off can arrive that lies before a Note On already sent. The matrix
/// leaves no such Note On without a Note Off:
///
/// - a cell remembers the latest time of the Note Ons it sent, and of the
///   Note Offs it held back the one with the latest time;
/// - when the last Note Off of a cell lies before a Note On already sent,
///   a second Note Off follows it: the one held back, when it does not
///   lie before that Note On, and else a Note Off at the time of that
///   Note On;
/// - a release, muting and a channel mode message that ends the notes
///   send the second Note Off always at the time of that Note On, so the
///   note falls silent as early as it can;
/// - within the time messages are sent ahead, a note can still end before
///   its last holder lets go or begin once more than it should.
///
/// A matrix is fed through one of the two entries. Both count into the
/// same cells; what enters without a time knows nothing of the times of
/// Note Ons sent before and ends a note with its one Note Off.
///
/// [release], [releaseChannel] and [releaseAll] let the app end notes
/// whose Note Off will never arrive, e.g. when a port disappears or the
/// app loses focus.
///
/// Channels and notes are 0-based. Arguments outside their ranges fail an
/// assertion in debug builds.
final class MidiNoteMatrix {
  /// Creates an empty matrix.
  ///
  /// - [midiOut] receives the messages the matrix sends on; may be set
  ///   later.
  /// - [midiOutTimed] receives the messages that entered with a time; may
  ///   be set later.
  /// - [initialSlots] the number of velocity slots every cell starts
  ///   with, at least 1.
  /// - [maxSlots] the number of Note Ons a cell counts at most, at least
  ///   [initialSlots].
  MidiNoteMatrix({
    this.midiOut,
    this.midiOutTimed,
    this.initialSlots = 5,
    this.maxSlots = 10,
  }) : assert(initialSlots >= 1),
       assert(maxSlots >= initialSlots),
       _slots = List.generate(
         channels * notes,
         (_) => Uint8List(initialSlots),
         growable: false,
       ),
       _counts = Uint32List(channels * notes),
       _retrigger = List.filled(channels, true),
       _muted = List.filled(channels, false);

  // ...........................................................................
  /// Processes [messages] in order and hands the messages that result to
  /// [midiOut] in one call.
  ///
  /// Note On, Note Off and the channel mode messages that end notes
  /// update the matrix and are sent by the rules of this class; every
  /// other message passes through unchanged. [midiOut] is not called when
  /// no message results.
  void midiIn(List<MidiMessage> messages) {
    final out = <MidiTimedMessage>[];
    for (final message in messages) {
      _process(message, null, out);
    }
    _send(out, timed: false);
  }

  // ...........................................................................
  /// Processes [messages] in the order of the list, each at its time, and
  /// hands the messages that result to [midiOutTimed] in one call.
  ///
  /// The rules are those of [midiIn]. A message that passes keeps its
  /// time; the Note Off of a retriggered note gets the time of its Note
  /// On, the Note Offs a channel mode message causes get its time. When
  /// the last Note Off of a note lies before a Note On already sent, a
  /// second Note Off with a later time follows it, so that no note is
  /// left sounding. [midiOutTimed] is not called when no message results.
  void midiInTimed(List<MidiTimedMessage> messages) {
    final out = <MidiTimedMessage>[];
    for (final (:message, :time) in messages) {
      _process(message, time, out);
    }
    _send(out, timed: true);
  }

  // ...........................................................................
  /// Sends a Note Off for [note] on [channel] when the note is held and
  /// frees its cell; sends nothing otherwise.
  ///
  /// With [time] the Note Off goes to [midiOutTimed] at that time, and a
  /// second one follows when a Note On was sent with a later time;
  /// without it the Note Off goes to [midiOut].
  void release({required int channel, required int note, MidiTime? time}) {
    final out = <MidiTimedMessage>[];
    _release(_cell(channel, note), time, out);
    _send(out, timed: time != null);
  }

  /// Sends a Note Off for every held note of [channel] and frees its
  /// cells; [time] as in [release].
  void releaseChannel(int channel, {MidiTime? time}) {
    assert(channel >= 0 && channel < channels);
    final out = <MidiTimedMessage>[];
    _releaseChannel(channel, time, out);
    _send(out, timed: time != null);
  }

  /// Sends a Note Off for every held note and empties the matrix; [time]
  /// as in [release].
  void releaseAll({MidiTime? time}) {
    final out = <MidiTimedMessage>[];
    for (final key in List.of(_activeNotes)) {
      _release(_cell(key.channel, key.note), time, out);
    }
    _send(out, timed: time != null);
  }

  /// Empties the matrix without sending anything.
  void reset() {
    for (var cell = 0; cell < _counts.length; cell++) {
      if (_counts[cell] == 0) continue;
      _slots[cell].fillRange(0, _counts[cell], 0);
      _counts[cell] = 0;
    }
    _activeNotes.clear();
    _sentOnTimes.clear();
    _heldBackOffs.clear();
  }

  // ...........................................................................
  /// Whether a repeated Note On on [channel] is sent as Note Off plus
  /// Note On.
  ///
  /// When false, a note that already sounds is left alone until its last
  /// Note Off arrives. The default is true for every channel.
  bool retriggerRepeatedNoteOns(int channel) {
    assert(channel >= 0 && channel < channels);
    return _retrigger[channel];
  }

  /// Sets [retriggerRepeatedNoteOns] of [channel] to [value].
  void setRetriggerRepeatedNoteOns({
    required int channel,
    required bool value,
  }) {
    assert(channel >= 0 && channel < channels);
    _retrigger[channel] = value;
  }

  // ...........................................................................
  /// Whether [channel] is muted: its notes are counted but not sent.
  ///
  /// The default is false for every channel.
  bool isMuted(int channel) {
    assert(channel >= 0 && channel < channels);
    return _muted[channel];
  }

  /// Mutes or unmutes [channel].
  ///
  /// Muting sends a Note Off for every note held on the channel, in the
  /// order the notes became active. Unmuting sends a Note On for every
  /// note still held, with the velocity of the Note On that arrived last.
  /// Setting the value a channel already has sends nothing.
  ///
  /// With [time] the messages go to [midiOutTimed] at that time, and
  /// muting sends a second Note Off for a note whose Note On was sent
  /// with a later time; without it they go to [midiOut].
  void setMuted({required int channel, required bool value, MidiTime? time}) {
    assert(channel >= 0 && channel < channels);
    if (_muted[channel] == value) return;
    _muted[channel] = value;

    final out = <MidiTimedMessage>[];
    for (final key in _activeNotes) {
      if (key.channel != channel) continue;
      final cell = _cell(channel, key.note);
      if (value) {
        _end(cell, MidiNoteOff(channel: channel, note: key.note), time, out);
      } else {
        _sendOn(
          cell,
          MidiNoteOn(
            channel: channel,
            note: key.note,
            velocity: _slots[cell][_counts[cell] - 1],
          ),
          time,
          out,
        );
      }
    }
    _send(out, timed: time != null);
  }

  // ...........................................................................
  /// Whether at least one Note On holds [note] on [channel].
  bool isActive({required int channel, required int note}) =>
      _counts[_cell(channel, note)] > 0;

  /// The number of Note Ons that hold [note] on [channel].
  int count({required int channel, required int note}) =>
      _counts[_cell(channel, note)];

  /// The velocities of the Note Ons that hold [note] on [channel], in the
  /// order they arrived; empty when the note is not held.
  ///
  /// The list is an unmodifiable snapshot.
  List<int> velocities({required int channel, required int note}) {
    final cell = _cell(channel, note);
    return _slots[cell].sublist(0, _counts[cell]).asUnmodifiableView();
  }

  /// All slots of the cell of [note] on [channel]: the velocity of every
  /// Note On that holds the note, then 0 for every free slot.
  ///
  /// The list is an unmodifiable snapshot.
  List<int> slots({required int channel, required int note}) =>
      _slots[_cell(channel, note)].sublist(0).asUnmodifiableView();

  // ...........................................................................
  /// The cells that hold at least one note, in the order they became
  /// active.
  ///
  /// The list is a live, unmodifiable view.
  late final List<MidiKey> activeNotes = UnmodifiableListView(_activeNotes);

  /// Receives the messages the matrix sends on; null drops them.
  MidiMessageCallback? midiOut;

  /// Receives the messages that entered with a time, each with its time;
  /// null drops them.
  MidiTimedMessageCallback? midiOutTimed;

  /// The number of velocity slots every cell starts with.
  final int initialSlots;

  /// The number of Note Ons a cell counts at most; the slots of a cell
  /// never grow beyond it.
  final int maxSlots;

  // ...........................................................................
  /// The number of channels.
  static const int channels = 16;

  /// The number of notes per channel.
  static const int notes = 128;

  // ...........................................................................
  final List<Uint8List> _slots;
  final Uint32List _counts;
  final List<bool> _retrigger;
  final List<bool> _muted;
  final List<MidiKey> _activeNotes = [];

  /// Per cell the latest time of the Note Ons sent on while it is held.
  final Map<int, MidiTime> _sentOnTimes = {};

  /// Per cell the Note Off with the latest time among those held back.
  final Map<int, MidiTimedMessage> _heldBackOffs = {};

  int _cell(int channel, int note) {
    assert(channel >= 0 && channel < channels);
    assert(note >= 0 && note < notes);
    return channel * notes + note;
  }

  /// Applies [message] to the matrix and adds what it sends to [out];
  /// [time] is null for a message that entered without one.
  void _process(
    MidiMessage message,
    MidiTime? time,
    List<MidiTimedMessage> out,
  ) {
    switch (message) {
      case final MidiNoteOn noteOn when noteOn.isNoteOff:
        _noteOff(noteOn, noteOn.channel, noteOn.note, time, out);
      case final MidiNoteOn noteOn:
        _noteOn(noteOn, time, out);
      case final MidiNoteOff noteOff:
        _noteOff(noteOff, noteOff.channel, noteOff.note, time, out);
      case final MidiControlChange change when _endsNotes(change):
        _releaseChannel(change.channel, time, out);
        _add(change, time, out);
      default:
        _add(message, time, out);
    }
  }

  void _noteOn(MidiNoteOn message, MidiTime? time, List<MidiTimedMessage> out) {
    final cell = _cell(message.channel, message.note);
    final count = _counts[cell];
    _write(cell, count, message.velocity);
    final muted = _muted[message.channel];
    if (count == 0) {
      _activeNotes.add(MidiKey(channel: message.channel, note: message.note));
      if (!muted) _sendOn(cell, message, time, out);
    } else if (!muted && _retrigger[message.channel]) {
      _add(
        MidiNoteOff(channel: message.channel, note: message.note),
        time,
        out,
      );
      _sendOn(cell, message, time, out);
    }
  }

  /// Adds the Note On [message] of [cell] to [out] and remembers its
  /// [time] when it is the latest one sent for the cell.
  void _sendOn(
    int cell,
    MidiNoteOn message,
    MidiTime? time,
    List<MidiTimedMessage> out,
  ) {
    _add(message, time, out);
    if (time == null) return;
    final sent = _sentOnTimes[cell];
    if (sent == null || time.isAfter(sent)) _sentOnTimes[cell] = time;
  }

  /// Writes [velocity] into slot [count] of [cell] and counts it, growing
  /// the cell up to [maxSlots]; a full cell keeps its count and takes the
  /// velocity into the slot filled last.
  void _write(int cell, int count, int velocity) {
    var slots = _slots[cell];
    if (count == maxSlots) {
      slots[count - 1] = velocity;
      return;
    }
    if (count == slots.length) {
      slots = Uint8List(min(slots.length * 2, maxSlots))..setAll(0, slots);
      _slots[cell] = slots;
    }
    slots[count] = velocity;
    _counts[cell] = count + 1;
  }

  void _noteOff(
    MidiMessage message,
    int channel,
    int note,
    MidiTime? time,
    List<MidiTimedMessage> out,
  ) {
    final cell = _cell(channel, note);
    final count = _counts[cell];
    if (count == 0) {
      _add(message, time, out);
      return;
    }
    _slots[cell][count - 1] = 0;
    _counts[cell] = count - 1;
    if (count == 1) {
      _removeActive(channel, note);
      if (_muted[channel]) {
        _forgetTimes(cell);
      } else {
        _end(cell, message, time, out, heldBack: _heldBackOffs[cell]);
      }
    } else if (time != null) {
      final heldBack = _heldBackOffs[cell];
      if (heldBack == null || !time.isBefore(heldBack.time)) {
        _heldBackOffs[cell] = (message: message, time: time);
      }
    }
  }

  /// Releases every held note of [channel] into [out].
  void _releaseChannel(
    int channel,
    MidiTime? time,
    List<MidiTimedMessage> out,
  ) {
    for (final key in List.of(_activeNotes)) {
      if (key.channel == channel) _release(_cell(channel, key.note), time, out);
    }
  }

  /// Frees [cell] and adds a Note Off to [out] when the cell holds a note.
  void _release(int cell, MidiTime? time, List<MidiTimedMessage> out) {
    final count = _counts[cell];
    if (count == 0) return;
    _slots[cell].fillRange(0, count, 0);
    _counts[cell] = 0;
    final channel = cell ~/ notes;
    final note = cell % notes;
    _removeActive(channel, note);
    if (_muted[channel]) {
      _forgetTimes(cell);
    } else {
      _end(cell, MidiNoteOff(channel: channel, note: note), time, out);
    }
  }

  /// Adds the Note Off [message] that ends the note of [cell] to [out].
  ///
  /// When [time] lies before a Note On already sent for the cell, a
  /// second Note Off follows: [heldBack], when it does not lie before that
  /// Note On, and else a Note Off at the time of that Note On. Forgets the
  /// times of the cell.
  void _end(
    int cell,
    MidiMessage message,
    MidiTime? time,
    List<MidiTimedMessage> out, {
    MidiTimedMessage? heldBack,
  }) {
    _add(message, time, out);
    final sentOn = _sentOnTimes[cell];
    _forgetTimes(cell);
    if (time == null || sentOn == null || !sentOn.isAfter(time)) return;
    if (heldBack != null && !heldBack.time.isBefore(sentOn)) {
      out.add(heldBack);
    } else {
      out.add((
        message: MidiNoteOff(channel: cell ~/ notes, note: cell % notes),
        time: sentOn,
      ));
    }
  }

  void _forgetTimes(int cell) {
    _sentOnTimes.remove(cell);
    _heldBackOffs.remove(cell);
  }

  void _removeActive(int channel, int note) => _activeNotes.removeWhere(
    (active) => active.channel == channel && active.note == note,
  );

  /// Whether [change] is a channel mode message that ends the notes of
  /// its channel: All Sound Off, All Notes Off, Omni Off, Omni On, Mono On
  /// or Poly On (MIDI 1.0 Detailed Specification, channel mode messages).
  static bool _endsNotes(MidiControlChange change) =>
      change.controller == MidiControllers.allSoundOff ||
      change.controller >= MidiControllers.allNotesOff;

  /// Adds [message] to [out]; a message without [time] gets the epoch,
  /// which [_send] drops again.
  static void _add(
    MidiMessage message,
    MidiTime? time,
    List<MidiTimedMessage> out,
  ) => out.add((message: message, time: time ?? MidiTime.zero));

  /// Hands [out] to [midiOutTimed] when [timed] is true, and else its
  /// messages to [midiOut].
  void _send(List<MidiTimedMessage> out, {required bool timed}) {
    if (out.isEmpty) return;
    if (timed) {
      midiOutTimed?.call(out);
    } else {
      midiOut?.call([for (final entry in out) entry.message]);
    }
  }
}
