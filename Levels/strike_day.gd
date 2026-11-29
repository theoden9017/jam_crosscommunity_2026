class_name StrikeDay
extends Node3D

## Una giornata di sciopero del livello: va assegnato ai nodi Parte1, Parte2, ... ParteN.
## Tutto ciò che sta dentro questa Parte esiste solo in questa giornata;
## ciò che sta fuori dalle Parti esiste in tutte le giornate del livello.
## Il numero di giornate del livello è il numero di Parti.
## Spawn: un nodo SpawnXX messo dentro la Parte è attivo solo in questa giornata.

## Dialogo mostrato prima dell'inizio della giornata (vuoto = nessun dialogo).
@export_file("*.txt") var intro_dialogue: String
## Ondate e obiettivo di questa giornata (vuoto = quella di default del LevelCore).
@export var wave_table: WaveTable
