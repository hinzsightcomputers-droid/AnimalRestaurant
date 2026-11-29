# GameEvents (autoload): game-wide signals, so game logic can announce things
# without knowing who displays them (the HUD listens).
extends Node

signal message(text: String)
signal did(what: String, player_index: int)  # A chef did something worth noting (the Guide's evening walk-through listens): "shop", "fish", "forage". player_index -1: everyone playing.


# Show a short message to the players (and print it for debugging).
func done(what: String, player_index := -1) -> void:
	did.emit(what, player_index)


func announce(text: String) -> void:
	print(text)
	message.emit(text)
