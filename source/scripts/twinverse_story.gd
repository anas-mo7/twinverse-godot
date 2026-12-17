extends Node
## The one place the surprise lives.
##
## Malak's world is not saved anywhere and does not depend on a relay, a host or
## Anas being online: it is a fixed seed plus a small structure built from code,
## so opening the app on the day is enough to land in it.
##
## Changing the words of the message is a one-line edit here and a rebuild.
## PLACEHOLDER: the real message from Anas is not written yet. Replace the text
## between the quotes below and nothing else.

const MALAK_WORLD_SEED: int = 240906      # fixed: her world is the same every time
const MALAK_ROOM_CODE: String = "malak"   # what the invite link carries
const MALAK_STATION_NAME: String = "Malak"

const MALAK_MESSAGE: String = "PLACEHOLDER - Anas's message to Malak goes here."

const FORCED_SEED_SETTING: String = "twinverse/forced_world_seed"


## True only in the build exported for Malak. One project, two exports, one
## feature tag: nothing else about the code changes between them.
func is_malak_build() -> bool:
	return OS.has_feature("malak_build")


## The world seed a room asks for, or 0 when the room picks its own.
func seed_for_room(room_code: String) -> int:
	return MALAK_WORLD_SEED if room_code == MALAK_ROOM_CODE else 0
