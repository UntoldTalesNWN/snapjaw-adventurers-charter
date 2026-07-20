# Snapjaw Adventurer's Charter

A standalone SQL module for TurtleWoW-compatible MaNGOS servers that grants every newly created character an **Adventurer's Charter**.

The Charter can be handed to an **Expedition Registrar** to advance a character to a configurable target level. With the default configuration, any character from **level 1 through level 14** can use the Charter to reach **level 15**.

## How it works

The installer:

1. Creates one reusable **Expedition Registrar** creature template.
2. Creates one Registrar spawn in each enabled starting area.
3. Creates the **Adventurer's Charter** item.
4. Creates one level-specific hand-in quest for every supported character level.
5. Assigns one Charter to every valid race/class combination in `playercreateinfo`.
6. Calculates each quest variant's reward from `player_xp_for_level` and the configured quest XP rate.
7. Verifies the installation and reports whether the expected records were created.

A character sees only the quest variant matching their current level. Each variant uses that same level as its quest level, preventing normal gray-quest XP reduction from changing the intended reward.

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
- Supports every character level from `START_LEVEL` through `TARGET_LEVEL - 1`
- Creates a separate exact-level quest variant for each supported level
- Automatically calculates the remaining XP required to reach the target level
- Supports a configurable quest XP rate
- Uses custom IDs that can be changed before installation
- Safe, rerunnable installation
- Validates custom IDs, the complete quest-ID range, source templates, XP rows, race/class combinations, and installation counts

## Scope

This module intentionally manages only:

- The Adventurer's Charter item
- The level-specific Charter hand-in quests
- The Expedition Registrar template and spawns
- Charter starter-item assignments

It **does not add, remove, or validate bags, mounts, or riding skills**. Those belong in the main Snapjaw Starter Package or another dedicated module so that each database feature has one clear owner.

Starter-item assignments affect **newly created characters only**. Existing characters do not automatically receive a Charter when this SQL is imported. A GM can give an existing character the default Charter item with:

```text
.additem 900001 1
```

Use the configured `CHARTER_ITEM_ID` instead when the default item ID was changed.

## Configuration

Review Sections 1–3 at the beginning of:

```text
sql/install.sql
```

The main gameplay settings are:

```sql
SET @QUEST_XP_RATE := 10.0;
SET @START_LEVEL   := 1;
SET @TARGET_LEVEL  := 15;
```

With these defaults, the module supports levels **1 through 14** and advances each supported character to level **15**.

### Quest XP rate

`@QUEST_XP_RATE` must match the following setting in `mangosd.conf`:

```text
Rate.XP.Quest
```

For each supported level, the installer sums the base XP required from that level through `TARGET_LEVEL - 1`, then divides the result by `QUEST_XP_RATE` to determine the reward stored in the corresponding quest row.

### Level-specific quests

A single fixed quest reward cannot accurately serve every starting level because MaNGOS applies normal quest-level XP scaling. The module therefore creates one exact-level quest variant per supported level:

```text
Level 1  -> XP required from level 1 to 15
Level 2  -> XP required from level 2 to 15
...
Level 14 -> XP required from level 14 to 15
```

A character who already has progress within their current level retains that progress after reaching the target level.

Characters at `TARGET_LEVEL` or above cannot accept any Charter quest variant.

### Custom IDs

The default custom IDs are:

```sql
SET @CHARTER_ITEM_ID  := 900001;
SET @CHARTER_QUEST_ID := 900001;
SET @REGISTRAR_NPC_ID := 900001;
```

These IDs belong to different tables, so using the same numeric value is valid.

`CHARTER_QUEST_ID` is the **first ID in a consecutive range**. The number of quest IDs used is:

```text
TARGET_LEVEL - START_LEVEL
```

With the default settings, the module owns:

```text
quest_template entries 900001 through 900014
```

Make sure the entire calculated quest-ID range is unused before the first installation. The installer validates the range and stops when it finds unrelated rows unless the explicit replacement override is enabled.

Changing IDs after installation creates a second set of records unless the old IDs are removed separately.

## Mounts and riding

The Adventurer's Charter module does **not** grant mounts or riding skills.

In the main Snapjaw Starter Package, these settings control that separate behavior:

```sql
SET @MANAGE_APPRENTICE_RIDING := 1;
SET @GIVE_APPRENTICE_RIDING   := 1;
SET @GIVE_RACIAL_MOUNTS       := 1;
```

With those switches enabled, newly created characters receive Apprentice Riding and one race-appropriate collection mount. This affects newly created characters only.

## Installation

Before importing:

1. Stop the world server.
2. Create a backup of the world database.
3. Review the settings, calculated quest-ID range, and spawn coordinates in `sql/install.sql`.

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

When upgrading from version 1.0 or 1.1, the existing single quest at the base quest ID is replaced by the complete level-specific quest range.

On reinstall, the module replaces its own item, quest variants, NPC template, NPC spawns, quest relations, and Charter starter assignments. It does not touch bags, mounts, riding skills, or unrelated quests and NPCs unless the explicit foreign-ID replacement override is enabled.

## Verification

The installer prints one reward-calculation row for every supported character level and should finish with:

```text
INSTALLATION OK
```

With the default configuration, the important counts are:

```text
charter_quest_variants   = 14
expected_quest_variants  = 14
registrar_templates      = 1
registrar_spawns         = 8
expected_registrar_spawns = 8
quest_starter_relations  = 14
quest_finisher_relations = 14
```

The current database state can also be checked manually:

```sql
SELECT
    entry,
    MinLevel,
    MaxLevel,
    QuestLevel,
    RewXP
FROM quest_template
WHERE entry BETWEEN 900001 AND 900014
ORDER BY entry;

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

Use the configured IDs and calculated quest-ID range instead of the defaults when they were changed.

## License

Released under the **MIT License**.
