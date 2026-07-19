# Snapjaw Level Token

A standalone SQL module for TurtleWoW-compatible servers that adds a configurable token for advancing a character to a target level.

The default configuration advances an eligible character to level 15.

## Features

- Adds a custom level token item
- Configurable target level
- Prevents use when the character is already at or above the target level
- Designed for the Snapjaw TurtleWoW server project
- Distributed as a single SQL installation file

## Installation

Import:

```text
sql/install.sql

into the TurtleWoW world database.

Example:

mysql -u USER -p DATABASE_NAME < sql/install.sql

Review the configuration section at the beginning of the SQL file before importing it.

Snapjaw integration

This repository can be included in Snapjaw as a Git submodule at:

modules/snapjaw-level-token
Compatibility

Designed for the database structure used by the TurtleWoW server source supported by Snapjaw.

Back up your database before installing or updating the module.

License

Released under the MIT License.

This project is an independent community project and is not affiliated with Turtle WoW.
