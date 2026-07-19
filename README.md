# Snapjaw Adventurer's Charter

A standalone SQL module for TurtleWoW-compatible servers that grants newly created characters an **Adventurer's Charter**.

The Charter can be handed to an **Expedition Registrar** to award enough quest experience to advance from a configurable starting level to a configurable target level. By default, it advances a new character from **level 1 to level 15**.


## Features

- Adds the **Adventurer's Charter** starter item
- Adds an **Expedition Registrar** NPC
- Adds a configurable hand-in quest
- Automatically calculates the required quest XP for the configured target level
- Configurable quest XP rate
- Safe, rerunnable installation
- Validates custom IDs and structural templates before making changes


## Installation

Review the configuration sections at the beginning of:

```text
sql/install.sql
```

Then import the module into your TurtleWoW world database:

```bash
mysql -u USER -p DATABASE_NAME < sql/install.sql
```

> **Important**
>
> - Stop the world server before importing the SQL.
> - Create a database backup before installing or updating the module.


## Configuration

The configured quest XP rate **must** match the following setting in `mangosd.conf`:

```text
Rate.XP.Quest
```

The default configuration is:

```text
START_LEVEL  = 1
TARGET_LEVEL = 15
```

Starter item assignments affect **newly created characters only**.


## License

Released under the **MIT License**.
