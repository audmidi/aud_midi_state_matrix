<!--
@license
Copyright (c) audanika

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Der Notenmatrix die Zeit eines Ereignisses geben

## Motivation

- `MidiNoteMatrix` zählt die Note Ons, die eine Note halten, in der
  Reihenfolge ihres Eintreffens. Das stimmt, solange Nachrichten wirken,
  wenn sie ankommen.
- Die Schritte einer Sequenz werden oft im Voraus gesendet, jeder mit der
  Zeit, zu der er klingen soll. Dann kann ein Note Off ankommen, das vor
  einem schon gesendeten Note On liegt.
- Mit diesem frühen Note Off stand die Zählung auf null. Das spätere war
  zurückgehalten worden, und das Note On dazwischen blieb ohne Ende: Die
  Note hing.

## Strategie

- Ein zweiter Eingang neben dem heutigen: `midiInTimed` nimmt Nachrichten
  mit einer `MidiTime`, `midiOutTimed` empfängt sie. Wer `midiIn` ruft,
  ändert nichts.
- Die Matrix zählt weiter in der Reihenfolge des Eintreffens. Sie führt
  keine Warteschlange und braucht keine Uhr; sie sorgt nur dafür, dass
  jedes gesendete Note On ein Note Off bekommt, das nicht vor ihm liegt.
- Jede Regel ist ein Test, und ein Test mit 500 zufälligen Mischungen
  dreier Quellen prüft, dass nichts weiterklingt.

## Realisierung 1: Nachrichten mit einer Zeit

- Eine Nachricht, die durchläuft, behält ihre Zeit. Das Note Off einer neu
  angeschlagenen Note bekommt die Zeit ihres Note On.
- Nachrichten in der Reihenfolge ihrer Zeiten ergeben, was `midiIn`
  ergibt; ein Test vergleicht beide Eingänge über 2000 zufällige
  Nachrichten.
- Beide Eingänge teilen sich eine Implementierung.

## Realisierung 2: kein Note On ohne Note Off

- Eine Zelle merkt sich die späteste Zeit der gesendeten Note Ons und von
  den zurückgehaltenen Note Offs das mit der spätesten Zeit.
- Liegt das letzte Note Off vor einem schon gesendeten Note On, folgt das
  zurückgehaltene nach. Liegt auch das vor dem Note On, tritt ein Note Off
  zur Zeit des Note On an seine Stelle.
- Wurde das spätere Note On verworfen, weil Retrigger aus ist, genügt ein
  Note Off.

## Realisierung 3: Loslassen und Stummschalten

- `release`, `releaseChannel`, `releaseAll` und `setMuted` nehmen eine
  optionale `time` und senden dann an `midiOutTimed`.
- Sie und die Channel-Mode-Nachrichten beenden ein im Voraus gesendetes
  Note On zu seiner eigenen Zeit und nicht zu der des zurückgehaltenen
  Note Off: Wer eine Note loslässt, will so früh wie möglich Stille.

## Offene Punkte

- Innerhalb des Vorlaufs kann eine Note enden, bevor ihr letzter Halter
  loslässt, oder einmal zu oft beginnen. Nur eine Warteschlange in der
  Reihenfolge der Zeit könnte das vermeiden.
- Eine Matrix wird über einen der beiden Eingänge gespeist. Was ohne Zeit
  hereinkommt, weiß nichts von den Zeiten früher gesendeter Note Ons.
- Ein im Voraus gesendetes Note On lässt sich nicht zurücknehmen; es
  bekommt sein Note Off zur selben Zeit.
