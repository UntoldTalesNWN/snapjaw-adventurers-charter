# Snapjaw Adventurer's Charter

A standalone SQL module for TurtleWoW-compatible servers that gives newly created characters an Adventurer's Charter.

The Charter can be handed to an Expedition Registrar to grant enough quest experience to advance from a configurable starting level to a configurable target level. The default configuration advances a level-1 character to level 15.

## Features

- Adds the Adventurer's Charter item
- Adds an Expedition Registrar NPC
- Adds a configurable hand-in quest
- Calculates the XP required for the configured target level
- Configurable quest XP rate
- Optional starter bag
- Safe, rerunnable installation
- Validates custom IDs and structural templates before installation

## Installation

Review the configuration sections at the beginning of:

```text
sql/install.sql

Then import the file into the TurtleWoW world database:

mysql -u USER -p DATABASE_NAME < sql/install.sql

Stop the world server and create a database backup before importing the module.

Important configuration

The configured quest XP rate must match Rate.XP.Quest in mangosd.conf.

The default configuration uses:

START_LEVEL  = 1
TARGET_LEVEL = 15

Starter item assignments affect newly created characters only.

Snapjaw integration

This repository can be included in Snapjaw as a Git submodule at:

modules/snapjaw-adventurers-charter
Compatibility

Designed for the TurtleWoW/MaNGOS database structure used by the Snapjaw server project.

License

Released under the MIT License.

This project is an independent community project and is not affiliated with Turtle WoW.
