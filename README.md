# Snapjaw Adventurer's Charter

A standalone SQL module for TurtleWoW-compatible MaNGOS servers that grants every newly created character an **Adventurer's Charter**.

The Charter can be handed to an **Expedition Registrar** to complete a configurable quest that awards enough quest experience to advance from a configured starting level to a configured target level. By default, the module is configured for **level 1 to level 15**.

## How it works

The installer:

1. Creates one reusable **Expedition Registrar** creature template.
2. Creates one Registrar spawn in each enabled starting area.
3. Creates the **Adventurer's Charter** item and hand-in quest.
4. Assigns one Charter to every valid race/class combination in `playercreateinfo`.
5. Calculates the stored quest reward from `player_xp_for_level` and the configured quest XP rate.
6. Verifies the installation and reports whether the expected records were created.

A character may accept and complete the quest at any Expedition Registrar created by the module.

## Registrar locations

The default configuration creates **one NPC template and eight NPC spawns**:

| Starting area | Races served |
| --- | --- |
| Northshire | Human |
| Valley of Trials | Orc and Troll |
| Coldridge Valley | Dwarf and Gnome |
| Shadowglen | Night Elf |
| Deathknell | Undead |
| Camp Narache | Tauren |
| Goblin starting area | Goblin |
| High Elf starting area | High Elf |

All eight spawn rows are enabled by default. Individual locations can be disabled or moved in Section 3 of `sql/install.sql`.

## Features

- Adds the **Adventurer's Charter** starter item
- Adds the **Expedition Registrar** NPC template
- Adds a Registrar to every configured starting area
- Adds a configurable hand-in quest
- Automatically calculates the quest XP required for the configured level range
- Supports a configurable quest XP rate
- Supports configurable quest acceptance levels
- Uses custom IDs that can be changed before installation
- Safe, rerunnable installation
- Validates custom IDs, source templates, XP rows, race/class combinations, and installation counts before and after changes

## Scope

This module intentionally manages only:

- The Adventurer's Charter item
- The Charter hand-in quest
- The Expedition Registrar template and spawns
- Charter starter-item assignments

It **does not add, remove, or validate starter bags**. Starter bags should be owned by the main Snapjaw Starter Package or another dedicated module so that only one script manages those assignments.

Starter-item assignments affect **newly created characters only**. Existing characters do not automatically receive a Charter when this SQL is imported.

## Configuration

Review Sections 1–3 at the beginning of:

```text
sql/install.sql
```

The main gameplay settings are:

```sql
SET @QUEST_XP_RATE    := 10.0;
SET @START_LEVEL      := 1;
SET @TARGET_LEVEL     := 15;
SET @MIN_ACCEPT_LEVEL := 1;
SET @MAX_ACCEPT_LEVEL := 1;
```

### Quest XP rate

`@QUEST_XP_RATE` must match the following setting in `mangosd.conf`:

```text
Rate.XP.Quest
```

The installer sums the base XP required for levels `START_LEVEL` through `TARGET_LEVEL - 1`, then divides that total by `QUEST_XP_RATE` to determine the quest reward stored in the database.

### Quest acceptance level

The default settings allow the quest to be accepted only at level 1:

```text
MIN_ACCEPT_LEVEL = 1
MAX_ACCEPT_LEVEL = 1
```

Increase `MAX_ACCEPT_LEVEL` only after confirming the desired result for characters who turn in the Charter after gaining levels by other means.

### Custom IDs

The default custom IDs are:

```sql
SET @CHARTER_ITEM_ID  := 900001;
SET @CHARTER_QUEST_ID := 900001;
SET @REGISTRAR_NPC_ID := 900001;
```

These IDs belong to different tables, so using the same numeric value is valid. Change them before the first installation when the IDs are already occupied.

Changing IDs after installation creates a second set of records unless the old IDs are removed separately.

## Installation

Before importing:

1. Stop the world server.
2. Create a backup of the world database.
3. Review the settings and spawn coordinates in `sql/install.sql`.

Import the module into the TurtleWoW world database:

```bash
mysql -u USER -p tw_world < sql/install.sql
```

Then start the world server again.

> The relevant TurtleWoW world tables are commonly MyISAM tables. The installer therefore performs validation before destructive changes instead of relying on transactional rollback.

## Updating or reinstalling

The installer is designed to be rerun with the same configured IDs.

A normal update is:

```bash
git pull
mysql -u USER -p tw_world < sql/install.sql
```

Stop the world server and back up the database before rerunning the installer.

On reinstall, the module replaces its own item, quest, NPC template, NPC spawns, quest relations, and Charter starter assignments. It does not touch bag assignments or unrelated quests and NPCs unless the explicit foreign-ID replacement override is enabled.

## Verification

The installer prints verification counts and should finish with:

```text
INSTALLATION OK
```

With the default configuration, the important NPC counts are:

```text
registrar_templates        = 1
registrar_spawns           = 8
expected_registrar_spawns  = 8
quest_starter_relations    = 1
quest_finisher_relations   = 1
```

The current database state can also be checked manually:

```sql
SELECT COUNT(*) AS registrar_templates
FROM creature_template
WHERE entry = 900001;

SELECT
    COUNT(*) AS registrar_spawns,
    COUNT(DISTINCT map) AS maps_used
FROM creature
WHERE id = 900001;

SELECT
    map,
    position_x,
    position_y,
    position_z,
    orientation
FROM creature
WHERE id = 900001
ORDER BY map, position_x, position_y;
```

Use the configured value of `@REGISTRAR_NPC_ID` instead of `900001` when the default ID was changed.

## License

Released under the **MIT License**.
