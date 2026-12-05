<!--
@license
Copyright (c) audanika

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Kanäle der Notenmatrix stummschalten

## Motivation

- `MidiNoteMatrix` weiß, welche Noten auf jedem Kanal gehalten werden.
  Einen Kanal eine Weile stummzuschalten und später zurückzuholen, ging
  nicht, ohne dieses Wissen zu verlieren.
- Die Nachrichten eines Kanals vor der Matrix zu verwerfen, ließe seine
  klingenden Noten hängen und vergäße die inzwischen gedrückten.
- Die Matrix ist die Stelle, die es richtig machen kann: Sie beendet, was
  klingt, zählt weiter und stellt wieder her, was noch gehalten wird.

## Strategie

- Ein Mute-Flag pro MIDI-Kanal, gelesen mit `isMuted(channel)` und gesetzt
  mit `setMuted(channel:, value:)`; anfangs ist kein Kanal stumm.
- Die Matrix zählt die Noten eines stummen Kanals weiter, weiß also immer,
  was gehalten wird, sendet aber keine davon.
- Ein Wechsel des Flags sendet die Note Offs oder Note Ons, die den
  Ausgang auf den neuen Stand bringen.
- Jede Regel ist ein Test.

## Realisierung 1: Stummschalten und Aufheben

- Stummschalten sendet ein Note Off für jede auf dem Kanal gehaltene Note,
  in der Reihenfolge, in der die Noten aktiv wurden.
- Aufheben sendet ein Note On für jede noch gehaltene Note, mit der
  Velocity des zuletzt angekommenen Note On.
- Den Wert zu setzen, den ein Kanal schon hat, sendet nichts; ebenso das
  Stummschalten eines Kanals ohne gehaltene Noten.
- Der Kanal wird wie in den anderen Methoden mit einem Assert geprüft.

## Realisierung 2: ein stummer Kanal

- Note Ons und die Note Offs gehaltener Noten werden gezählt und nicht
  gesendet; wiederholte Note Ons lösen keinen Retrigger aus.
- Noten, die bei stummem Kanal gespielt werden, klingen, sobald die
  Stummschaltung aufgehoben wird.
- `release`, `releaseChannel`, `releaseAll` und die Channel-Mode-Nachrichten
  geben die Zellen eines stummen Kanals frei und senden kein Note Off: Es
  ging hinaus, als der Kanal stummgeschaltet wurde.
- Andere Nachrichten als Note On und Note Off laufen wie bisher durch
  einen stummen Kanal, und andere Kanäle sind nicht betroffen.
- Ein Note Off einer nicht gehaltenen Note wird wie bisher weitergereicht.

## Realisierung 3: Dokumentation

- Der Klassenkommentar von `MidiNoteMatrix` listet die Regeln eines
  stummen Kanals.
- Die README nennt `setMuted`; die `index.jsonc` ergänzt Zusammenfassung
  und Domäne um das Stummschalten pro Kanal.

## Offene Punkte

- Die Noten eines stummen Kanals bleiben in `activeNotes` und `isActive`;
  wer gehaltene Noten anzeigt, muss `isMuted` fragen, um sie von klingenden
  zu unterscheiden.
- `reset()` ändert die Mute-Flags nicht.
- Es gibt keinen Aufruf, der mehrere Kanäle auf einmal stummschaltet.
