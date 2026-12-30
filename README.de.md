# aud_midi_state_matrix

[English](README.md) | Deutsch

[![CI](https://github.com/audmidi/aud_midi_state_matrix/actions/workflows/quick_check.yaml/badge.svg)](https://github.com/audmidi/aud_midi_state_matrix/actions/workflows/quick_check.yaml)
[![pub package](https://img.shields.io/pub/v/aud_midi_state_matrix.svg)](https://pub.dev/packages/aud_midi_state_matrix)

Matrizen der aktiven MIDI-Noten und der aktuellen Controller-Werte pro
Kanal: Velocity-Slots, midiOut-Callback, Retrigger pro Kanal. Beide
Matrizen reichen die verarbeiteten Nachrichten an einen `midiOut`-Callback
weiter und stehen so in einer Kette vor einem Ausgang.

Teil der aud_midi-Familie, siehe [aud_midi](https://github.com/audmidi/aud_midi).

## Motivation

Ein MIDI-Strom hinterlässt Zustand: welche Noten auf welchem Kanal
klingen und der aktuelle Wert jedes Controllers. Ohne diesen Zustand
beendet das erste NoteOff eine Note, die zwei Eingänge gemeinsam spielen,
wiederholte NoteOns stapeln sich am Ausgang, und ein NoteOff, das nie
ankommt, lässt eine Note endlos klingen. Dieses Paket hält diesen Zustand
in zwei Matrizen:

- Zählen, wie viele NoteOns eine Note halten, damit zusammengeführte
  Eingänge sie erst mit dem letzten NoteOff loslassen
- Ein wiederholtes NoteOn neu anschlagen oder den klingenden Ton in Ruhe
  lassen, pro Kanal
- Keine Note hängen lassen, wenn Nachrichten vor ihrer Zeit gesendet werden
  und durcheinander ankommen
- Die Liste der aktiven Noten bereithalten, ohne die Matrix zu durchsuchen
- Den letzten Wert jedes Controllers pro Kanal merken
- Reines Dart ohne I/O; einzige Abhängigkeit ist `aud_midi_standard`

## Installation

```bash
dart pub add aud_midi_state_matrix
```

## Verwendung

Eine Kette aus Notenmatrix und Controllermatrix vor einem druckenden
Ausgang, derselbe Code wie
[example/aud_midi_state_matrix_example.dart](example/aud_midi_state_matrix_example.dart):

```dart
import 'package:aud_midi_standard/aud_midi_standard.dart';
import 'package:aud_midi_state_matrix/aud_midi_state_matrix.dart';

void main() {
  // A chain: note matrix -> controller matrix -> output
  final controllers = MidiControllerMatrix(
    midiOut: (messages) => print('out: $messages'),
  );
  final notes = MidiNoteMatrix(midiOut: controllers.midiIn);

  const on50 = MidiNoteOn(channel: 9, note: 67, velocity: 50);
  const on60 = MidiNoteOn(channel: 9, note: 67, velocity: 60);
  const off = MidiNoteOff(channel: 9, note: 67);

  // Two Note Ons hold the note, only the last Note Off releases it.
  notes.midiIn([on50]); // out: the Note On
  notes.midiIn([on60]); // out: a Note Off, then the new Note On
  print(notes.slots(channel: 9, note: 67)); // [50, 60, 0, 0, 0]
  print(notes.activeNotes); // [MidiKey(channel: 9, note: 67)]
  notes.midiIn([off]); // nothing, the note is still held
  notes.midiIn([off]); // out: the Note Off

  // Without retrigger a sounding note is left alone.
  notes.setRetriggerRepeatedNoteOns(channel: 9, value: false);
  notes.midiIn([on50, on60, off, off]); // out: the Note On, the Note Off

  // Controller values are remembered on the way through.
  notes.midiIn([
    const MidiControlChange(channel: 9, controller: 1, value: 100),
  ]);
  print(controllers.value(channel: 9, controller: 1)); // 100
  print(controllers.entries);
}
```

Es gibt aus:

```text
out: [MidiNoteOn(channel: 9, note: 67, velocity: 50)]
out: [MidiNoteOff(channel: 9, note: 67, velocity: 64), MidiNoteOn(channel: 9, note: 67, velocity: 60)]
[50, 60, 0, 0, 0]
[MidiKey(channel: 9, note: 67)]
out: [MidiNoteOff(channel: 9, note: 67, velocity: 64)]
out: [MidiNoteOn(channel: 9, note: 67, velocity: 50), MidiNoteOff(channel: 9, note: 67, velocity: 64)]
out: [MidiControlChange(channel: 9, controller: 1, value: 100)]
100
[MidiControlChange(channel: 9, controller: 1, value: 100)]
```

## Grenzen

- Noch nicht: Reset All Controllers (CC 121) in der Controller-Matrix,
  14-Bit-Controller-Paare, RPN/NRPN, MIDI-2.0-Nachrichten
- Eine Zelle zählt höchstens `maxSlots` NoteOns (Standard 10); ein
  weiteres NoteOn ersetzt nur die Velocity des zuletzt belegten Slots
- Kein I/O: die Matrizen stehen zwischen einem Port und einem Ausgang,
  öffnen aber keinen

## Dokumentation

- [Plan des Tickets aud_midi_02](https://github.com/audmidi/aud_midi_pm/blob/main/doc/2026-Q4/tickets/2026-10-27-aud_midi_02-track-active-notes.md)
- [Entscheidung state-001: Notenzellen sind Stapel von Velocity-Slots](https://github.com/audmidi/aud_midi_pm/blob/main/doc/2026-Q4/concepts/decisions/state-001.md)
- [Guides](doc/guides/)
- [Blog](doc/de/blog/)

## Funktionsweise

- `MidiNoteMatrix`: 16 Kanäle × 128 Noten, Velocity-Slots pro Zelle
  (anfangs 5, bei Bedarf verdoppelt, höchstens 10), `midiIn` und `midiOut`,
  `retriggerRepeatedNoteOns` pro Kanal, `activeNotes` als Liste von
  `MidiKey`, `release`, `releaseChannel`, `releaseAll`, `reset`
- `setMuted` schaltet einen Kanal stumm: seine gehaltenen Noten bekommen
  ihre Note Offs, neue Noten werden gezählt, aber nicht gesendet, und beim
  Aufheben bekommt jede noch gehaltene Note ein Note On
- `midiInTimed` und `midiOutTimed` nehmen und senden jede Nachricht mit
  ihrer `MidiTime`; auch `release`, `releaseChannel`, `releaseAll` und
  `setMuted` nehmen eine `time`
- All Sound Off, All Notes Off und die Mode-Nachrichten, die es
  einschließen (CC 120, 123 bis 127), lassen die gehaltenen Noten ihres
  Kanals los
- `MidiControllerMatrix`: 16 Kanäle × 128 Controller, der letzte Wert pro
  Zelle, `midiIn` und `midiOut` als Durchleitung, `value`, `set`,
  `entries` als Liste von `MidiControlChange`, `reset`, `resetChannel`
- `midiOut` ist ein `MidiMessageCallback`; `MidiKey`, `MidiControlChange`
  und der Callback-Typ kommen aus `aud_midi_standard`

Jede Zelle der `MidiNoteMatrix` ist ein Stapel von Velocity-Slots. Ein
NoteOn schreibt seine Velocity in den ersten freien Slot, ein NoteOff gibt
den zuletzt belegten Slot frei; die Zahl der belegten Slots sagt, wie
viele NoteOns die Note halten. Die Regeln in Richtung `midiOut`, `n` ist
die Zahl belegter Slots vor der Nachricht:

| Eingang | Zustand | Retrigger an | Retrigger aus |
| --- | --- | --- | --- |
| NoteOn | n = 0 | NoteOn senden | NoteOn senden |
| NoteOn | n ≥ 1 | NoteOff (Release 64), dann das neue NoteOn | nichts |
| NoteOff | n ≥ 2 | nichts | nichts |
| NoteOff | n = 1 | das NoteOff senden, wie empfangen | wie links |
| NoteOff | n = 0 | unverändert weiterreichen, kein Hänger | wie links |

Ein NoteOn mit Velocity 0 gilt als NoteOff. Alle anderen Nachrichten
laufen unverändert und in Reihenfolge durch. Eine Zelle zählt höchstens
`maxSlots` NoteOns (Standard 10): ein weiteres NoteOn wird nach den Regeln
oben gesendet, ersetzt aber nur die Velocity des zuletzt belegten Slots,
so dass ein Strom von NoteOns ohne NoteOffs die Matrix nicht wachsen
lässt.

Ein NoteOff, das nie ankommt, ließe eine Note endlos klingen. Drei Dinge
beenden solche Noten: All Sound Off, All Notes Off und die
Mode-Nachrichten, die es einschließen (CC 120, 123 bis 127), senden für
jede gehaltene Note ihres Kanals ein NoteOff, bevor sie durchlaufen;
`release`, `releaseChannel` und `releaseAll` tun dasselbe auf Zuruf, etwa
wenn ein Port verschwindet oder die App den Fokus verliert. Die
`MidiControllerMatrix` merkt sich jeden Control Change und reicht alle
Nachrichten weiter, so dass beide Matrizen verkettet werden können.

Nachrichten, die vor ihrer Zeit gesendet werden, etwa die Schritte einer
Sequenz, kommen über `midiInTimed` herein. Die Matrix zählt in der
Reihenfolge des Eintreffens, das letzte NoteOff kann also vor einem NoteOn
liegen, das schon gesendet ist:

```dart
final timed = MidiNoteMatrix(midiOutTimed: print);
timed.midiInTimed([
  (message: on50, time: const MidiTime(0)), // ein Finger hält die Note
  (message: on60, time: const MidiTime(100000)), // ein Schritt im Voraus
  (message: off, time: const MidiTime(150000)), // zurückgehalten
]);
timed.midiInTimed([
  (message: off, time: const MidiTime(50000)), // der Finger lässt los
]); // Ausgang: das NoteOff bei 50000 und das zurückgehaltene bei 150000
```

Das zurückgehaltene NoteOff folgt nach; liegt es vor jenem NoteOn, tritt
ein NoteOff zur Zeit des NoteOn an seine Stelle. Loslassen auf Zuruf,
Stummschalten und die Channel-Mode-Nachrichten beenden ein solches NoteOn
immer zu seiner eigenen Zeit. So bleibt keine Note hängen; innerhalb des
Vorlaufs kann eine Note weiter zu früh enden oder einmal zu oft beginnen.
Nachrichten, die in der Reihenfolge ihrer Zeiten ankommen, ergeben, was
`midiIn` ergibt. Eine Matrix wird über einen der beiden Eingänge
gespeist: Was ohne Zeit hereinkommt, weiß nichts von den Zeiten früher
gesendeter NoteOns.

## Status

Vor 1.0 — die API kann sich zwischen Minor-Versionen ändern. 100 %
Testabdeckung.

## Mitwirken

Siehe [doc/guides/develop-guide.md](doc/guides/develop-guide.md).

## Lizenz

MIT — siehe [LICENSE](LICENSE).
