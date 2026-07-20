USE tw_world;

-- =====================================================================
-- Adventurer's Charter
-- Safe, rerunnable installer for TurtleWoW / MaNGOS world databases
-- =====================================================================
--
-- FEATURE
--   Every newly created character receives:
--     * Adventurer's Charter
--
--   The Charter starts and completes a level-specific hand-in quest at an
--   Expedition Registrar. One quest variant is generated for every level
--   from START_LEVEL through TARGET_LEVEL - 1. Each variant awards the
--   remaining quest XP needed to reach TARGET_LEVEL.
--
-- IMPORTANT
--   * QUEST_XP_RATE must match Rate.XP.Quest in mangosd.conf.
--   * The Charter starter assignment affects newly created characters only.
--   * Stop the world server before installing database changes.
--   * The TurtleWoW world tables used here are commonly MyISAM tables.
--     MyISAM does not provide transactional rollback, so this installer
--     validates all important assumptions before deleting existing rows.
--   * Keep a database backup before applying custom world changes.
--
-- NORMAL CUSTOMIZATION
--   Edit Sections 1-3 only. The implementation begins at Section 4.
-- =====================================================================


-- =====================================================================
-- 1. GAMEPLAY SETTINGS
-- =====================================================================

-- Must match Rate.XP.Quest in mangosd.conf.
SET @QUEST_XP_RATE       := 10.0;

-- Every character level in this inclusive/exclusive range is supported.
-- With the defaults, characters at levels 1 through 14 can use the Charter
-- and are advanced to level 15.
SET @START_LEVEL         := 1;
SET @TARGET_LEVEL        := 15;

-- Custom IDs owned by this feature.
-- CHARTER_QUEST_ID is the first ID in a consecutive quest-ID range. The
-- installer creates TARGET_LEVEL - START_LEVEL quest variants. With the
-- defaults, quest IDs 900001 through 900014 are used.
-- Changing these after installation creates a second copy unless the old
-- IDs are uninstalled first.
SET @CHARTER_ITEM_ID     := 900001;
SET @CHARTER_QUEST_ID    := 900001;
SET @REGISTRAR_NPC_ID    := 900001;

-- This standalone module intentionally does not manage starter bags.
-- Keep bag assignments in the main Snapjaw Starter Package or another
-- dedicated module so there is only one owner for those rows.

-- Safety override. Leave at 0.
-- Set to 1 only when deliberately replacing unrelated rows that already use
-- one of the configured custom IDs. A normal rerun of this feature is allowed
-- automatically when the existing rows form a recognizable installation.
SET @ALLOW_FOREIGN_ID_REPLACEMENT := 0;


-- =====================================================================
-- 2. VISIBLE NAMES AND TEXT
-- =====================================================================

SET @CHARTER_ITEM_NAME := 'Adventurer''s Charter';
SET @CHARTER_ITEM_DESCRIPTION :=
    'Present this charter to an Expedition Registrar when you are ready to begin your greater adventure.';
SET @CHARTER_ITEM_DISPLAY_ID := 16161;

SET @REGISTRAR_NAME    := 'Expedition Registrar';
SET @REGISTRAR_SUBNAME := 'Adventurers'' Registry';
SET @REGISTRAR_LEVEL   := 5;
SET @REGISTRAR_FACTION := 35;
SET @REGISTRAR_RESPAWN_SECONDS := 120;

SET @QUEST_TITLE := 'The Adventurer''s Charter';
SET @QUEST_DETAILS :=
    'Your charter confirms that you have completed the necessary preparations for field service. Present it when you are ready to leave the training grounds behind.';
SET @QUEST_OBJECTIVES :=
    'Present your Adventurer''s Charter to the Expedition Registrar.';
SET @QUEST_OFFER_REWARD_TEXT :=
    'Everything appears to be in order. Your charter is recognized, and your true adventure begins now. Experience may be granted, but wisdom must still be earned.';
SET @QUEST_REQUEST_ITEMS_TEXT :=
    'Let me see your Adventurer''s Charter.';
SET @QUEST_OBJECTIVE_TEXT_1 := 'Adventurer''s Charter';


-- =====================================================================
-- 3. STRUCTURAL TEMPLATES AND SPAWNS
-- =====================================================================

-- Existing live rows used only as structural templates.
-- The source NPC controls the inherited display/model and base combat data.
SET @SOURCE_ITEM_ID  := 745;
SET @SOURCE_QUEST_ID := 16;
SET @SOURCE_NPC_ID   := 11941;

-- Registrar spawn locations.
-- Set enabled to 0 to omit a location. Coordinates may be customized here.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_spawns;

CREATE TEMPORARY TABLE tmp_charter_spawns (
    location_name VARCHAR(64)     NOT NULL,
    enabled       TINYINT UNSIGNED NOT NULL DEFAULT 1,
    map_id        SMALLINT UNSIGNED NOT NULL,
    position_x    DECIMAL(12,5)   NOT NULL,
    position_y    DECIMAL(12,5)   NOT NULL,
    position_z    DECIMAL(12,5)   NOT NULL,
    orientation   DECIMAL(10,5)   NOT NULL,
    PRIMARY KEY (location_name)
);

INSERT INTO tmp_charter_spawns (
    location_name, enabled, map_id,
    position_x, position_y, position_z, orientation
)
VALUES
    ('Human - Northshire',                  1, 0, -8936.00000,  -139.00000,   83.45000, 2.70514),
    ('Orc and Troll - Valley of Trials',   1, 1,  -610.00000, -4254.00000,   39.04000, 2.87459),
    ('Dwarf and Gnome - Coldridge Valley', 1, 0, -6233.00000,   317.50000,  383.14000, 2.06663),
    ('Night Elf - Shadowglen',             1, 1, 10321.50000,   817.50000, 1326.51000, 2.20170),
    ('Undead - Deathknell',                1, 0,  1682.00000,  1665.00000,  135.85000, 1.99682),
    ('Tauren - Camp Narache',              1, 1, -2915.50000,  -260.50000,   53.02000, 2.26083),
    ('Goblin starting area',               1, 1,  -230.00000, -7164.50000,   16.55000, 4.47684),
    ('High Elf starting area',             1, 0,  3207.50000, -2506.00000,  111.80000, 0.72664);


-- =====================================================================
-- 4. PREFLIGHT VALIDATION - NORMALLY DO NOT EDIT
-- =====================================================================
--
-- The helper procedure is created only for validation and dropped directly
-- afterwards. Validation runs before any permanent feature rows are deleted.
-- =====================================================================

DROP PROCEDURE IF EXISTS sp_tmp_adventurers_charter_preflight;

DELIMITER //

CREATE PROCEDURE sp_tmp_adventurers_charter_preflight()
BEGIN
    DECLARE v_source_count              INT DEFAULT 0;
    DECLARE v_xp_row_count              INT DEFAULT 0;
    DECLARE v_valid_combo_count         INT DEFAULT 0;
    DECLARE v_foreign_collision_count   INT DEFAULT 0;
    DECLARE v_total_base_xp             DECIMAL(20,0) DEFAULT 0;
    DECLARE v_message                   VARCHAR(255);

    -- Basic setting validation.
    IF @QUEST_XP_RATE IS NULL OR @QUEST_XP_RATE <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: QUEST_XP_RATE must be greater than 0.';
    END IF;

    IF @START_LEVEL IS NULL
       OR @TARGET_LEVEL IS NULL
       OR @START_LEVEL < 1
       OR @TARGET_LEVEL <= @START_LEVEL
       OR @START_LEVEL <> FLOOR(@START_LEVEL)
       OR @TARGET_LEVEL <> FLOOR(@TARGET_LEVEL) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: START_LEVEL and TARGET_LEVEL are invalid.';
    END IF;

    SET @EXPECTED_QUEST_VARIANTS := @TARGET_LEVEL - @START_LEVEL;
    SET @CHARTER_QUEST_ID_LAST :=
        @CHARTER_QUEST_ID + @EXPECTED_QUEST_VARIANTS - 1;

    IF @ALLOW_FOREIGN_ID_REPLACEMENT IS NULL
       OR @ALLOW_FOREIGN_ID_REPLACEMENT NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: ALLOW_FOREIGN_ID_REPLACEMENT must be 0 or 1.';
    END IF;

    IF @CHARTER_ITEM_ID IS NULL
       OR @CHARTER_QUEST_ID IS NULL
       OR @REGISTRAR_NPC_ID IS NULL
       OR @CHARTER_ITEM_ID <= 0
       OR @CHARTER_QUEST_ID <= 0
       OR @REGISTRAR_NPC_ID <= 0
       OR @CHARTER_QUEST_ID_LAST > 2147483647 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: custom IDs or calculated quest-ID range are invalid.';
    END IF;

    IF @CHARTER_ITEM_ID = @SOURCE_ITEM_ID
       OR @SOURCE_QUEST_ID BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
       OR @REGISTRAR_NPC_ID = @SOURCE_NPC_ID THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: a custom ID or quest-ID range overlaps a source template ID.';
    END IF;

    -- Required source templates must exist exactly once.
    SELECT COUNT(*) INTO v_source_count
    FROM item_template
    WHERE entry = @SOURCE_ITEM_ID;

    IF v_source_count <> 1 THEN
        SET v_message = CONCAT(
            'Adventurers Charter: source item ', @SOURCE_ITEM_ID,
            ' was not found exactly once.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;

    SELECT COUNT(*) INTO v_source_count
    FROM quest_template
    WHERE entry = @SOURCE_QUEST_ID;

    IF v_source_count <> 1 THEN
        SET v_message = CONCAT(
            'Adventurers Charter: source quest ', @SOURCE_QUEST_ID,
            ' was not found exactly once.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;

    SELECT COUNT(*) INTO v_source_count
    FROM creature_template
    WHERE entry = @SOURCE_NPC_ID;

    IF v_source_count <> 1 THEN
        SET v_message = CONCAT(
            'Adventurers Charter: source NPC ', @SOURCE_NPC_ID,
            ' was not found exactly once.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;

    -- playercreateinfo is the canonical list of valid race/class combinations.
    SELECT COUNT(*) INTO v_valid_combo_count
    FROM playercreateinfo;

    IF v_valid_combo_count = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: playercreateinfo contains no valid race/class combinations.';
    END IF;

    -- Require a complete XP row range; missing rows must not silently reduce XP.
    SELECT
        COUNT(*),
        COALESCE(SUM(xp_for_next_level), 0)
    INTO
        v_xp_row_count,
        v_total_base_xp
    FROM player_xp_for_level
    WHERE lvl >= @START_LEVEL
      AND lvl < @TARGET_LEVEL;

    IF v_xp_row_count <> @EXPECTED_QUEST_VARIANTS THEN
        SET v_message = CONCAT(
            'Adventurers Charter: expected ', @EXPECTED_QUEST_VARIANTS,
            ' XP rows but found ', v_xp_row_count, '.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;

    IF v_total_base_xp < 1
       OR CEIL(v_total_base_xp / @QUEST_XP_RATE) > 2147483647 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: calculated quest XP is outside the supported range.';
    END IF;

    -- Reject unrelated rows in the IDs owned by this feature. Recognizable
    -- rows from version 1.0/1.1 or a previous level-range installation are
    -- allowed and will be replaced safely by the rerunnable installer.
    SELECT
          (SELECT COUNT(*)
           FROM item_template
           WHERE entry = @CHARTER_ITEM_ID
             AND COALESCE(name, '') <> @CHARTER_ITEM_NAME)
        + (SELECT COUNT(*)
           FROM quest_template
           WHERE entry BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
             AND NOT (
                 ReqItemId1 = @CHARTER_ITEM_ID
                 AND COALESCE(Title, '') = @QUEST_TITLE
             ))
        + (SELECT COUNT(*)
           FROM creature_template
           WHERE entry = @REGISTRAR_NPC_ID
             AND COALESCE(name, '') <> @REGISTRAR_NAME)
        + (SELECT COUNT(*)
           FROM creature_questrelation
           WHERE quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
             AND id <> @REGISTRAR_NPC_ID)
        + (SELECT COUNT(*)
           FROM creature_involvedrelation
           WHERE quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
             AND id <> @REGISTRAR_NPC_ID)
    INTO v_foreign_collision_count;

    IF v_foreign_collision_count > 0
       AND @ALLOW_FOREIGN_ID_REPLACEMENT = 0 THEN
        SET v_message = CONCAT(
            'Configured IDs contain ', v_foreign_collision_count,
            ' unrelated row(s). Use unused IDs or set the override to 1.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;
END//

DELIMITER ;

CALL sp_tmp_adventurers_charter_preflight();
DROP PROCEDURE IF EXISTS sp_tmp_adventurers_charter_preflight;

-- =====================================================================
-- 5. BUILD THE NEW RECORDS IN TEMPORARY TABLES
-- =====================================================================
-- Everything in this section is prepared before permanent feature rows are
-- removed. The source rows were already verified by the preflight procedure.
-- =====================================================================

DROP TEMPORARY TABLE IF EXISTS tmp_charter_starter_combinations;

CREATE TEMPORARY TABLE tmp_charter_starter_combinations (
    race    TINYINT UNSIGNED NOT NULL,
    `class` TINYINT UNSIGNED NOT NULL,
    PRIMARY KEY (race, `class`)
);

INSERT INTO tmp_charter_starter_combinations (race, `class`)
SELECT race, `class`
FROM playercreateinfo;

SELECT COUNT(*) INTO @EXPECTED_STARTER_ASSIGNMENTS
FROM tmp_charter_starter_combinations;

SELECT COUNT(*) INTO @EXPECTED_REGISTRAR_SPAWNS
FROM tmp_charter_spawns
WHERE enabled = 1;


-- Level-specific quest variants ---------------------------------------
-- Each character level receives its own exact-level quest variant. This
-- prevents the core's normal gray-quest XP reduction from changing the
-- intended boost and lets every supported character reach TARGET_LEVEL.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_levels;

CREATE TEMPORARY TABLE tmp_charter_levels (
    accept_level        SMALLINT UNSIGNED NOT NULL,
    quest_id            INT UNSIGNED      NOT NULL,
    base_xp_to_target   BIGINT UNSIGNED   NOT NULL,
    stored_reward_xp    INT UNSIGNED      NOT NULL,
    PRIMARY KEY (accept_level),
    UNIQUE KEY uq_tmp_charter_levels_quest (quest_id)
);

INSERT INTO tmp_charter_levels (
    accept_level,
    quest_id,
    base_xp_to_target,
    stored_reward_xp
)
SELECT
    current_level.lvl,
    @CHARTER_QUEST_ID + (current_level.lvl - @START_LEVEL),
    SUM(required_level.xp_for_next_level),
    CEIL(SUM(required_level.xp_for_next_level) / @QUEST_XP_RATE)
FROM player_xp_for_level AS current_level
JOIN player_xp_for_level AS required_level
  ON required_level.lvl >= current_level.lvl
 AND required_level.lvl < @TARGET_LEVEL
WHERE current_level.lvl >= @START_LEVEL
  AND current_level.lvl < @TARGET_LEVEL
GROUP BY current_level.lvl;


-- Item template --------------------------------------------------------
-- Intentionally inherited from SOURCE_ITEM_ID:
--   the full current table structure and any harmless fields not explicitly
--   overridden below.
--
-- Core-facing numeric values below are deliberately explicit. Change them
-- only after checking the corresponding TurtleWoW item enums.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_item;
CREATE TEMPORARY TABLE tmp_charter_item LIKE item_template;

INSERT INTO tmp_charter_item
SELECT *
FROM item_template
WHERE entry = @SOURCE_ITEM_ID;

UPDATE tmp_charter_item
SET
    entry             = @CHARTER_ITEM_ID,
    class             = 12, -- Quest item class
    subclass          = 0,
    name              = @CHARTER_ITEM_NAME,
    description       = @CHARTER_ITEM_DESCRIPTION,
    display_id        = @CHARTER_ITEM_DISPLAY_ID,
    quality           = 1,
    flags             = 0,
    buy_count         = 1,
    buy_price         = 0,
    sell_price        = 0,
    inventory_type    = 0,
    allowable_class   = -1,
    allowable_race    = -1,
    item_level        = 1,
    required_level    = 0,
    max_count         = 1,
    stackable         = 1,
    bonding           = 4,  -- Quest-item binding type
    page_text         = 0,
    page_language     = 0,
    page_material     = 0,
    start_quest       = 0,
    duration          = 0,
    script_name       = NULL;


-- NPC template ---------------------------------------------------------
-- Intentionally inherited from SOURCE_NPC_ID:
--   display/model, health, mana, armor, resistances, inhabit settings and
--   other base creature data not explicitly overridden below.
--
-- Explicitly cleared:
--   loot, trainer/vendor data, spells, equipment, scripts and movement.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_npc;
CREATE TEMPORARY TABLE tmp_charter_npc LIKE creature_template;

INSERT INTO tmp_charter_npc
SELECT *
FROM creature_template
WHERE entry = @SOURCE_NPC_ID;

UPDATE tmp_charter_npc
SET
    entry                = @REGISTRAR_NPC_ID,
    name                 = @REGISTRAR_NAME,
    subname              = @REGISTRAR_SUBNAME,
    gossip_menu_id       = 0,
    level_min            = @REGISTRAR_LEVEL,
    level_max            = @REGISTRAR_LEVEL,
    faction              = @REGISTRAR_FACTION,
    npc_flags            = 2, -- Quest giver
    speed_walk           = 1,
    speed_run            = 1.14286,
    scale                = 1,
    unit_flags           = 2, -- Non-attackable
    dynamic_flags        = 0,
    trainer_type         = 0,
    trainer_spell        = 0,
    trainer_class        = 0,
    trainer_race         = 0,
    loot_id              = 0,
    pickpocket_loot_id   = 0,
    skinning_loot_id     = 0,
    spell_id1            = 0,
    spell_id2            = 0,
    spell_id3            = 0,
    spell_id4            = 0,
    spell_list_id        = 0,
    pet_spell_list_id    = 0,
    spawn_spell_id       = 0,
    auras                = NULL,
    gold_min             = 0,
    gold_max             = 0,
    ai_name              = '',
    movement_type        = 0,
    civilian             = 1,
    racial_leader        = 0,
    equipment_id         = 0,
    trainer_id           = 0,
    vendor_id            = 0,
    phase_quest_id       = 0,
    script_name          = '';


-- Quest templates ------------------------------------------------------
-- The complete reward/objective set is cleared explicitly so that no reward,
-- reputation, spell, script or objective leaks in from SOURCE_QUEST_ID.
--
-- The temporary table initially drops its inherited primary key so the source
-- quest can be copied once per supported level. A helper column associates
-- each copied row with its level; the helper is removed before installation.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_quest;
CREATE TEMPORARY TABLE tmp_charter_quest LIKE quest_template;
ALTER TABLE tmp_charter_quest DROP PRIMARY KEY;
ALTER TABLE tmp_charter_quest
    ADD COLUMN charter_accept_level SMALLINT UNSIGNED NOT NULL DEFAULT 0;

INSERT INTO tmp_charter_quest
SELECT
    source_quest.*,
    levels.accept_level
FROM quest_template AS source_quest
CROSS JOIN tmp_charter_levels AS levels
WHERE source_quest.entry = @SOURCE_QUEST_ID;

UPDATE tmp_charter_quest AS charter_quest
JOIN tmp_charter_levels AS levels
  ON levels.accept_level = charter_quest.charter_accept_level
SET
    charter_quest.entry                     = levels.quest_id,
    charter_quest.Method                    = 2,
    charter_quest.ZoneOrSort                = 0,
    charter_quest.MinLevel                  = levels.accept_level,
    charter_quest.MaxLevel                  = levels.accept_level,
    charter_quest.QuestLevel                = levels.accept_level,
    charter_quest.Type                      = 0,
    charter_quest.RequiredClasses           = 0,
    charter_quest.RequiredRaces             = 0,
    charter_quest.RequiredSkill             = 0,
    charter_quest.RequiredSkillValue        = 0,
    charter_quest.RequiredCondition         = 0,
    charter_quest.RepObjectiveFaction       = 0,
    charter_quest.RepObjectiveValue         = 0,
    charter_quest.RequiredMinRepFaction     = 0,
    charter_quest.RequiredMinRepValue       = 0,
    charter_quest.RequiredMaxRepFaction     = 0,
    charter_quest.RequiredMaxRepValue       = 0,
    charter_quest.SuggestedPlayers          = 0,
    charter_quest.LimitTime                 = 0,
    charter_quest.QuestFlags                = 8,
    charter_quest.SpecialFlags              = 0,
    charter_quest.PrevQuestId               = 0,
    charter_quest.NextQuestId               = 0,
    charter_quest.ExclusiveGroup            = 0,
    charter_quest.NextQuestInChain          = 0,
    charter_quest.SrcItemId                 = 0,
    charter_quest.SrcItemCount              = 0,
    charter_quest.SrcSpell                  = 0,

    charter_quest.Title                     = @QUEST_TITLE,
    charter_quest.Details                   = @QUEST_DETAILS,
    charter_quest.Objectives                = @QUEST_OBJECTIVES,
    charter_quest.OfferRewardText           = @QUEST_OFFER_REWARD_TEXT,
    charter_quest.RequestItemsText          = @QUEST_REQUEST_ITEMS_TEXT,
    charter_quest.EndText                   = '',
    charter_quest.ObjectiveText1            = @QUEST_OBJECTIVE_TEXT_1,
    charter_quest.ObjectiveText2            = '',
    charter_quest.ObjectiveText3            = '',
    charter_quest.ObjectiveText4            = '',

    charter_quest.ReqItemId1                = @CHARTER_ITEM_ID,
    charter_quest.ReqItemId2                = 0,
    charter_quest.ReqItemId3                = 0,
    charter_quest.ReqItemId4                = 0,
    charter_quest.ReqItemCount1             = 1,
    charter_quest.ReqItemCount2             = 0,
    charter_quest.ReqItemCount3             = 0,
    charter_quest.ReqItemCount4             = 0,

    charter_quest.ReqSourceId1              = 0,
    charter_quest.ReqSourceId2              = 0,
    charter_quest.ReqSourceId3              = 0,
    charter_quest.ReqSourceId4              = 0,
    charter_quest.ReqSourceCount1           = 0,
    charter_quest.ReqSourceCount2           = 0,
    charter_quest.ReqSourceCount3           = 0,
    charter_quest.ReqSourceCount4           = 0,

    charter_quest.ReqCreatureOrGOId1        = 0,
    charter_quest.ReqCreatureOrGOId2        = 0,
    charter_quest.ReqCreatureOrGOId3        = 0,
    charter_quest.ReqCreatureOrGOId4        = 0,
    charter_quest.ReqCreatureOrGOCount1     = 0,
    charter_quest.ReqCreatureOrGOCount2     = 0,
    charter_quest.ReqCreatureOrGOCount3     = 0,
    charter_quest.ReqCreatureOrGOCount4     = 0,

    charter_quest.ReqSpellCast1             = 0,
    charter_quest.ReqSpellCast2             = 0,
    charter_quest.ReqSpellCast3             = 0,
    charter_quest.ReqSpellCast4             = 0,

    charter_quest.RewChoiceItemId1          = 0,
    charter_quest.RewChoiceItemId2          = 0,
    charter_quest.RewChoiceItemId3          = 0,
    charter_quest.RewChoiceItemId4          = 0,
    charter_quest.RewChoiceItemId5          = 0,
    charter_quest.RewChoiceItemId6          = 0,
    charter_quest.RewChoiceItemCount1       = 0,
    charter_quest.RewChoiceItemCount2       = 0,
    charter_quest.RewChoiceItemCount3       = 0,
    charter_quest.RewChoiceItemCount4       = 0,
    charter_quest.RewChoiceItemCount5       = 0,
    charter_quest.RewChoiceItemCount6       = 0,

    charter_quest.RewItemId1                = 0,
    charter_quest.RewItemId2                = 0,
    charter_quest.RewItemId3                = 0,
    charter_quest.RewItemId4                = 0,
    charter_quest.RewItemCount1             = 0,
    charter_quest.RewItemCount2             = 0,
    charter_quest.RewItemCount3             = 0,
    charter_quest.RewItemCount4             = 0,

    charter_quest.RewRepFaction1            = 0,
    charter_quest.RewRepFaction2            = 0,
    charter_quest.RewRepFaction3            = 0,
    charter_quest.RewRepFaction4            = 0,
    charter_quest.RewRepFaction5            = 0,
    charter_quest.RewRepValue1              = 0,
    charter_quest.RewRepValue2              = 0,
    charter_quest.RewRepValue3              = 0,
    charter_quest.RewRepValue4              = 0,
    charter_quest.RewRepValue5              = 0,

    charter_quest.RewXP                     = levels.stored_reward_xp,
    charter_quest.RewOrReqMoney             = 0,
    charter_quest.RewMoneyMaxLevel          = 0,
    charter_quest.RewSpell                  = 0,
    charter_quest.RewSpellCast              = 0,
    charter_quest.RewMailTemplateId         = 0,
    charter_quest.RewMailDelaySecs          = 0,
    charter_quest.RewMailMoney              = 0,

    charter_quest.PointMapId                = 0,
    charter_quest.PointX                    = 0,
    charter_quest.PointY                    = 0,
    charter_quest.PointOpt                  = 0,

    charter_quest.DetailsEmote1             = 0,
    charter_quest.DetailsEmote2             = 0,
    charter_quest.DetailsEmote3             = 0,
    charter_quest.DetailsEmote4             = 0,
    charter_quest.DetailsEmoteDelay1        = 0,
    charter_quest.DetailsEmoteDelay2        = 0,
    charter_quest.DetailsEmoteDelay3        = 0,
    charter_quest.DetailsEmoteDelay4        = 0,
    charter_quest.IncompleteEmote           = 0,
    charter_quest.CompleteEmote             = 0,
    charter_quest.OfferRewardEmote1         = 0,
    charter_quest.OfferRewardEmote2         = 0,
    charter_quest.OfferRewardEmote3         = 0,
    charter_quest.OfferRewardEmote4         = 0,
    charter_quest.OfferRewardEmoteDelay1    = 0,
    charter_quest.OfferRewardEmoteDelay2    = 0,
    charter_quest.OfferRewardEmoteDelay3    = 0,
    charter_quest.OfferRewardEmoteDelay4    = 0,
    charter_quest.StartScript               = 0,
    charter_quest.CompleteScript            = 0;

ALTER TABLE tmp_charter_quest DROP COLUMN charter_accept_level;
ALTER TABLE tmp_charter_quest ADD PRIMARY KEY (entry);

-- =====================================================================
-- 6. INSTALL / REINSTALL THE FEATURE
-- =====================================================================
-- No START TRANSACTION is used: the relevant MyISAM tables would not roll
-- back. The preflight section above is therefore the primary safety barrier.
-- =====================================================================

-- Normally remove only the exact relation owned by this feature.
-- Other quests on the same NPC, or the same quest on another NPC, are kept.
-- When the explicit foreign-ID override is enabled, all relations using either
-- configured ID are removed because the administrator chose to replace them.
DELETE FROM creature_questrelation
WHERE (
        id = @REGISTRAR_NPC_ID
        AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
      )
   OR (
        @ALLOW_FOREIGN_ID_REPLACEMENT = 1
        AND (
            id = @REGISTRAR_NPC_ID
            OR quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
        )
      );

DELETE FROM creature_involvedrelation
WHERE (
        id = @REGISTRAR_NPC_ID
        AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
      )
   OR (
        @ALLOW_FOREIGN_ID_REPLACEMENT = 1
        AND (
            id = @REGISTRAR_NPC_ID
            OR quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST
        )
      );

-- All spawns using the feature-owned NPC template are managed by this file.
DELETE FROM creature
WHERE id = @REGISTRAR_NPC_ID;

DELETE FROM quest_template
WHERE entry BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST;

DELETE FROM playercreateinfo_item
WHERE itemid = @CHARTER_ITEM_ID;

DELETE FROM item_template
WHERE entry = @CHARTER_ITEM_ID;

DELETE FROM creature_template
WHERE entry = @REGISTRAR_NPC_ID;

-- Install item, NPC template and quest.
INSERT INTO item_template
SELECT *
FROM tmp_charter_item;

INSERT INTO creature_template
SELECT *
FROM tmp_charter_npc;

INSERT INTO quest_template
SELECT *
FROM tmp_charter_quest;

-- Connect the Registrar to every level-specific quest variant as both
-- starter and finisher. At runtime, only the exact-level variant is available.
INSERT INTO creature_questrelation (id, quest)
SELECT @REGISTRAR_NPC_ID, quest_id
FROM tmp_charter_levels;

INSERT INTO creature_involvedrelation (id, quest)
SELECT @REGISTRAR_NPC_ID, quest_id
FROM tmp_charter_levels;

-- Install every enabled Registrar spawn in one readable, data-driven insert.
INSERT INTO creature (
    id,
    map,
    position_x,
    position_y,
    position_z,
    orientation,
    spawntimesecsmin,
    spawntimesecsmax,
    wander_distance,
    health_percent,
    mana_percent,
    movement_type,
    spawn_flags,
    visibility_mod
)
SELECT
    @REGISTRAR_NPC_ID,
    map_id,
    position_x,
    position_y,
    position_z,
    orientation,
    @REGISTRAR_RESPAWN_SECONDS,
    @REGISTRAR_RESPAWN_SECONDS,
    0,
    100,
    100,
    0,
    0,
    0
FROM tmp_charter_spawns
WHERE enabled = 1;

-- Give one Charter to every valid race/class combination.
INSERT INTO playercreateinfo_item (race, `class`, itemid, amount)
SELECT
    race,
    `class`,
    @CHARTER_ITEM_ID,
    1
FROM tmp_charter_starter_combinations;

-- =====================================================================
-- 7. VERIFICATION SUMMARY
-- =====================================================================

SELECT
    @QUEST_XP_RATE AS configured_quest_xp_rate,
    @START_LEVEL AS minimum_supported_level,
    (@TARGET_LEVEL - 1) AS maximum_supported_level,
    @TARGET_LEVEL AS target_level,
    @CHARTER_QUEST_ID AS first_quest_id,
    @CHARTER_QUEST_ID_LAST AS last_quest_id,
    @EXPECTED_QUEST_VARIANTS AS expected_quest_variants;

-- One row per supported character level. expected_effective_quest_xp is
-- equal to or slightly above base_xp_to_target because stored XP is rounded up
-- before Rate.XP.Quest is applied.
SELECT
    accept_level,
    quest_id,
    base_xp_to_target,
    stored_reward_xp,
    CEIL(stored_reward_xp * @QUEST_XP_RATE) AS expected_effective_quest_xp
FROM tmp_charter_levels
ORDER BY accept_level;

SELECT
    (SELECT COUNT(*) FROM item_template
        WHERE entry = @CHARTER_ITEM_ID) AS charter_items,
    (SELECT COUNT(*) FROM quest_template
        WHERE entry BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
        AS charter_quest_variants,
    @EXPECTED_QUEST_VARIANTS AS expected_quest_variants,
    (SELECT COUNT(*) FROM creature_template
        WHERE entry = @REGISTRAR_NPC_ID) AS registrar_templates,
    (SELECT COUNT(*) FROM creature
        WHERE id = @REGISTRAR_NPC_ID) AS registrar_spawns,
    @EXPECTED_REGISTRAR_SPAWNS AS expected_registrar_spawns,
    (SELECT COUNT(*) FROM creature_questrelation
        WHERE id = @REGISTRAR_NPC_ID
          AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
        AS quest_starter_relations,
    (SELECT COUNT(*) FROM creature_involvedrelation
        WHERE id = @REGISTRAR_NPC_ID
          AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
        AS quest_finisher_relations,
    (SELECT COUNT(*) FROM playercreateinfo_item
        WHERE itemid = @CHARTER_ITEM_ID) AS charter_starter_assignments,
    @EXPECTED_STARTER_ASSIGNMENTS AS expected_charter_assignments;

-- Expected result: INSTALLATION OK.
SELECT
    CASE
        WHEN (SELECT COUNT(*) FROM item_template
              WHERE entry = @CHARTER_ITEM_ID) = 1
         AND (SELECT COUNT(*) FROM quest_template
              WHERE entry BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
                = @EXPECTED_QUEST_VARIANTS
         AND (SELECT COUNT(*) FROM creature_template
              WHERE entry = @REGISTRAR_NPC_ID) = 1
         AND (SELECT COUNT(*) FROM creature
              WHERE id = @REGISTRAR_NPC_ID) = @EXPECTED_REGISTRAR_SPAWNS
         AND (SELECT COUNT(*) FROM creature_questrelation
              WHERE id = @REGISTRAR_NPC_ID
                AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
                = @EXPECTED_QUEST_VARIANTS
         AND (SELECT COUNT(*) FROM creature_involvedrelation
              WHERE id = @REGISTRAR_NPC_ID
                AND quest BETWEEN @CHARTER_QUEST_ID AND @CHARTER_QUEST_ID_LAST)
                = @EXPECTED_QUEST_VARIANTS
         AND (SELECT COUNT(*) FROM playercreateinfo_item
              WHERE itemid = @CHARTER_ITEM_ID) = @EXPECTED_STARTER_ASSIGNMENTS
        THEN 'INSTALLATION OK'
        ELSE 'CHECK THE VERIFICATION COUNTS ABOVE'
    END AS installation_status;

-- Expected result: no rows. The table does not necessarily enforce a unique
-- race/class/item key, so this explicitly checks for accidental duplicates.
SELECT
    race,
    `class`,
    itemid,
    COUNT(*) AS duplicate_count
FROM playercreateinfo_item
WHERE itemid = @CHARTER_ITEM_ID
GROUP BY race, `class`, itemid
HAVING COUNT(*) > 1;

-- =====================================================================
-- 8. CLEANUP
-- =====================================================================

DROP TEMPORARY TABLE IF EXISTS tmp_charter_item;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_npc;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_quest;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_levels;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_starter_combinations;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_spawns;
