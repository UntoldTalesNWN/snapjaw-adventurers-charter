USE tw_world;

-- =====================================================================
-- Adventurer's Charter
-- Safe, rerunnable installer for TurtleWoW / MaNGOS world databases
-- =====================================================================
--
-- FEATURE
--   Every newly created character receives:
--     * Adventurer's Charter
--     * Optional Portable Pocket Dimension (36-slot bag)
--
--   The Charter starts and completes a simple hand-in quest at an
--   Expedition Registrar. The reward is calculated to provide enough
--   quest XP to advance from START_LEVEL to TARGET_LEVEL.
--
-- IMPORTANT
--   * QUEST_XP_RATE must match Rate.XP.Quest in mangosd.conf.
--   * Starter items affect newly created characters only.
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

-- XP is summed for levels START_LEVEL through TARGET_LEVEL - 1.
SET @START_LEVEL         := 1;
SET @TARGET_LEVEL        := 15;

-- Levels at which the quest may be accepted.
-- Defaults preserve the original level-1-only behavior.
-- Raise MAX_ACCEPT_LEVEL only after confirming the desired in-game XP
-- behavior for characters who accept the quest at a later level.
SET @MIN_ACCEPT_LEVEL    := 1;
SET @MAX_ACCEPT_LEVEL    := 1;

-- Custom IDs owned by this feature.
-- Changing these after installation creates a second copy unless the old
-- IDs are uninstalled first.
SET @CHARTER_ITEM_ID     := 900001;
SET @CHARTER_QUEST_ID    := 900001;
SET @REGISTRAR_NPC_ID    := 900001;

-- Starter-bag behavior:
--   MANAGE = 1, GIVE = 1  -> ensure every valid new character gets the bag
--   MANAGE = 1, GIVE = 0  -> remove this bag from all starter assignments
--   MANAGE = 0            -> do not touch existing assignments for this bag
SET @MANAGE_STARTER_BAG  := 1;
SET @GIVE_STARTER_BAG    := 1;
SET @STARTER_BAG_ITEM_ID := 50004;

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
    DECLARE v_source_count          INT DEFAULT 0;
    DECLARE v_xp_row_count          INT DEFAULT 0;
    DECLARE v_valid_combo_count     INT DEFAULT 0;
    DECLARE v_collision_count       INT DEFAULT 0;
    DECLARE v_known_installation    TINYINT DEFAULT 0;
    DECLARE v_total_base_xp         DECIMAL(20,0) DEFAULT 0;
    DECLARE v_message               VARCHAR(255);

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

    IF @MIN_ACCEPT_LEVEL IS NULL
       OR @MAX_ACCEPT_LEVEL IS NULL
       OR @MIN_ACCEPT_LEVEL < 1
       OR @MAX_ACCEPT_LEVEL < @MIN_ACCEPT_LEVEL
       OR @MIN_ACCEPT_LEVEL <> FLOOR(@MIN_ACCEPT_LEVEL)
       OR @MAX_ACCEPT_LEVEL <> FLOOR(@MAX_ACCEPT_LEVEL) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: quest acceptance levels are invalid.';
    END IF;

    IF @MANAGE_STARTER_BAG IS NULL OR @MANAGE_STARTER_BAG NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: MANAGE_STARTER_BAG must be 0 or 1.';
    END IF;

    IF @GIVE_STARTER_BAG IS NULL OR @GIVE_STARTER_BAG NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: GIVE_STARTER_BAG must be 0 or 1.';
    END IF;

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
       OR @REGISTRAR_NPC_ID <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: custom IDs must be positive integers.';
    END IF;

    IF @CHARTER_ITEM_ID = @SOURCE_ITEM_ID
       OR @CHARTER_QUEST_ID = @SOURCE_QUEST_ID
       OR @REGISTRAR_NPC_ID = @SOURCE_NPC_ID THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: a custom ID must not equal its source template ID.';
    END IF;

    IF @CHARTER_ITEM_ID = @STARTER_BAG_ITEM_ID THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: charter and starter bag must use different item IDs.';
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

    -- The optional bag must exist when this installer is asked to grant it.
    IF @MANAGE_STARTER_BAG = 1 AND @GIVE_STARTER_BAG = 1 THEN
        SELECT COUNT(*) INTO v_source_count
        FROM item_template
        WHERE entry = @STARTER_BAG_ITEM_ID;

        IF v_source_count <> 1 THEN
            SET v_message = CONCAT(
                'Adventurers Charter: starter bag item ', @STARTER_BAG_ITEM_ID,
                ' was not found exactly once.'
            );
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
        END IF;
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

    IF v_xp_row_count <> (@TARGET_LEVEL - @START_LEVEL) THEN
        SET v_message = CONCAT(
            'Adventurers Charter: expected ', (@TARGET_LEVEL - @START_LEVEL),
            ' XP rows but found ', v_xp_row_count, '.'
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_message;
    END IF;

    SET @QUEST_REWARD_XP := CEIL(v_total_base_xp / @QUEST_XP_RATE);

    -- Conservative signed-INT ceiling; comfortably above normal quest rewards.
    IF @QUEST_REWARD_XP IS NULL
       OR @QUEST_REWARD_XP < 1
       OR @QUEST_REWARD_XP > 2147483647 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Adventurers Charter: calculated quest XP is outside the supported range.';
    END IF;

    -- Recognize a normal rerun by the core relationship between the three IDs.
    SELECT (
        EXISTS (
            SELECT 1 FROM item_template
            WHERE entry = @CHARTER_ITEM_ID
        )
        AND EXISTS (
            SELECT 1 FROM quest_template
            WHERE entry = @CHARTER_QUEST_ID
              AND ReqItemId1 = @CHARTER_ITEM_ID
        )
        AND EXISTS (
            SELECT 1 FROM creature_template
            WHERE entry = @REGISTRAR_NPC_ID
        )
        AND EXISTS (
            SELECT 1 FROM creature_questrelation
            WHERE id = @REGISTRAR_NPC_ID
              AND quest = @CHARTER_QUEST_ID
        )
        AND EXISTS (
            SELECT 1 FROM creature_involvedrelation
            WHERE id = @REGISTRAR_NPC_ID
              AND quest = @CHARTER_QUEST_ID
        )
    ) INTO v_known_installation;

    -- Detect existing rows that use feature-owned IDs but do not form a known
    -- installation. This catches accidental collisions and failed partial runs.
    SELECT
          (SELECT COUNT(*) FROM item_template
           WHERE entry = @CHARTER_ITEM_ID)
        + (SELECT COUNT(*) FROM quest_template
           WHERE entry = @CHARTER_QUEST_ID)
        + (SELECT COUNT(*) FROM creature_template
           WHERE entry = @REGISTRAR_NPC_ID)
        + (SELECT COUNT(*) FROM creature
           WHERE id = @REGISTRAR_NPC_ID)
        + (SELECT COUNT(*) FROM creature_questrelation
           WHERE id = @REGISTRAR_NPC_ID OR quest = @CHARTER_QUEST_ID)
        + (SELECT COUNT(*) FROM creature_involvedrelation
           WHERE id = @REGISTRAR_NPC_ID OR quest = @CHARTER_QUEST_ID)
        + (SELECT COUNT(*) FROM playercreateinfo_item
           WHERE itemid = @CHARTER_ITEM_ID)
    INTO v_collision_count;

    IF v_collision_count > 0
       AND v_known_installation = 0
       AND @ALLOW_FOREIGN_ID_REPLACEMENT = 0 THEN
        SET v_message = CONCAT(
            'Configured IDs have ', v_collision_count,
            ' related row(s) without a complete prior install. Use unused IDs or set the override to 1.'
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


-- Quest template -------------------------------------------------------
-- The complete reward/objective set is cleared explicitly so that no reward,
-- reputation, spell, script or objective leaks in from SOURCE_QUEST_ID.
DROP TEMPORARY TABLE IF EXISTS tmp_charter_quest;
CREATE TEMPORARY TABLE tmp_charter_quest LIKE quest_template;

INSERT INTO tmp_charter_quest
SELECT *
FROM quest_template
WHERE entry = @SOURCE_QUEST_ID;

UPDATE tmp_charter_quest
SET
    entry                     = @CHARTER_QUEST_ID,
    Method                    = 2,
    ZoneOrSort                = 0,
    MinLevel                  = @MIN_ACCEPT_LEVEL,
    MaxLevel                  = @MAX_ACCEPT_LEVEL,
    QuestLevel                = @START_LEVEL,
    Type                      = 0,
    RequiredClasses           = 0,
    RequiredRaces             = 0,
    RequiredSkill             = 0,
    RequiredSkillValue        = 0,
    RequiredCondition         = 0,
    RepObjectiveFaction       = 0,
    RepObjectiveValue         = 0,
    RequiredMinRepFaction     = 0,
    RequiredMinRepValue       = 0,
    RequiredMaxRepFaction     = 0,
    RequiredMaxRepValue       = 0,
    SuggestedPlayers          = 0,
    LimitTime                 = 0,
    QuestFlags                = 8,
    SpecialFlags              = 0,
    PrevQuestId               = 0,
    NextQuestId               = 0,
    ExclusiveGroup            = 0,
    NextQuestInChain          = 0,
    SrcItemId                 = 0,
    SrcItemCount              = 0,
    SrcSpell                  = 0,

    Title                     = @QUEST_TITLE,
    Details                   = @QUEST_DETAILS,
    Objectives                = @QUEST_OBJECTIVES,
    OfferRewardText           = @QUEST_OFFER_REWARD_TEXT,
    RequestItemsText          = @QUEST_REQUEST_ITEMS_TEXT,
    EndText                   = '',
    ObjectiveText1            = @QUEST_OBJECTIVE_TEXT_1,
    ObjectiveText2            = '',
    ObjectiveText3            = '',
    ObjectiveText4            = '',

    ReqItemId1                = @CHARTER_ITEM_ID,
    ReqItemId2                = 0,
    ReqItemId3                = 0,
    ReqItemId4                = 0,
    ReqItemCount1             = 1,
    ReqItemCount2             = 0,
    ReqItemCount3             = 0,
    ReqItemCount4             = 0,

    ReqSourceId1              = 0,
    ReqSourceId2              = 0,
    ReqSourceId3              = 0,
    ReqSourceId4              = 0,
    ReqSourceCount1           = 0,
    ReqSourceCount2           = 0,
    ReqSourceCount3           = 0,
    ReqSourceCount4           = 0,

    ReqCreatureOrGOId1        = 0,
    ReqCreatureOrGOId2        = 0,
    ReqCreatureOrGOId3        = 0,
    ReqCreatureOrGOId4        = 0,
    ReqCreatureOrGOCount1     = 0,
    ReqCreatureOrGOCount2     = 0,
    ReqCreatureOrGOCount3     = 0,
    ReqCreatureOrGOCount4     = 0,

    ReqSpellCast1             = 0,
    ReqSpellCast2             = 0,
    ReqSpellCast3             = 0,
    ReqSpellCast4             = 0,

    RewChoiceItemId1          = 0,
    RewChoiceItemId2          = 0,
    RewChoiceItemId3          = 0,
    RewChoiceItemId4          = 0,
    RewChoiceItemId5          = 0,
    RewChoiceItemId6          = 0,
    RewChoiceItemCount1       = 0,
    RewChoiceItemCount2       = 0,
    RewChoiceItemCount3       = 0,
    RewChoiceItemCount4       = 0,
    RewChoiceItemCount5       = 0,
    RewChoiceItemCount6       = 0,

    RewItemId1                = 0,
    RewItemId2                = 0,
    RewItemId3                = 0,
    RewItemId4                = 0,
    RewItemCount1             = 0,
    RewItemCount2             = 0,
    RewItemCount3             = 0,
    RewItemCount4             = 0,

    RewRepFaction1            = 0,
    RewRepFaction2            = 0,
    RewRepFaction3            = 0,
    RewRepFaction4            = 0,
    RewRepFaction5            = 0,
    RewRepValue1              = 0,
    RewRepValue2              = 0,
    RewRepValue3              = 0,
    RewRepValue4              = 0,
    RewRepValue5              = 0,

    RewXP                     = @QUEST_REWARD_XP,
    RewOrReqMoney             = 0,
    RewMoneyMaxLevel          = 0,
    RewSpell                  = 0,
    RewSpellCast              = 0,
    RewMailTemplateId         = 0,
    RewMailDelaySecs          = 0,
    RewMailMoney              = 0,

    PointMapId                = 0,
    PointX                    = 0,
    PointY                    = 0,
    PointOpt                  = 0,

    DetailsEmote1             = 0,
    DetailsEmote2             = 0,
    DetailsEmote3             = 0,
    DetailsEmote4             = 0,
    DetailsEmoteDelay1        = 0,
    DetailsEmoteDelay2        = 0,
    DetailsEmoteDelay3        = 0,
    DetailsEmoteDelay4        = 0,
    IncompleteEmote           = 0,
    CompleteEmote             = 0,
    OfferRewardEmote1         = 0,
    OfferRewardEmote2         = 0,
    OfferRewardEmote3         = 0,
    OfferRewardEmote4         = 0,
    OfferRewardEmoteDelay1    = 0,
    OfferRewardEmoteDelay2    = 0,
    OfferRewardEmoteDelay3    = 0,
    OfferRewardEmoteDelay4    = 0,
    StartScript               = 0,
    CompleteScript            = 0;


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
WHERE (id = @REGISTRAR_NPC_ID AND quest = @CHARTER_QUEST_ID)
   OR (
        @ALLOW_FOREIGN_ID_REPLACEMENT = 1
        AND (id = @REGISTRAR_NPC_ID OR quest = @CHARTER_QUEST_ID)
   );

DELETE FROM creature_involvedrelation
WHERE (id = @REGISTRAR_NPC_ID AND quest = @CHARTER_QUEST_ID)
   OR (
        @ALLOW_FOREIGN_ID_REPLACEMENT = 1
        AND (id = @REGISTRAR_NPC_ID OR quest = @CHARTER_QUEST_ID)
   );

-- All spawns using the feature-owned NPC template are managed by this file.
DELETE FROM creature
WHERE id = @REGISTRAR_NPC_ID;

DELETE FROM quest_template
WHERE entry = @CHARTER_QUEST_ID;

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

-- Connect the Registrar to the quest as both starter and finisher.
INSERT INTO creature_questrelation (id, quest)
VALUES (@REGISTRAR_NPC_ID, @CHARTER_QUEST_ID);

INSERT INTO creature_involvedrelation (id, quest)
VALUES (@REGISTRAR_NPC_ID, @CHARTER_QUEST_ID);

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

-- Manage the optional starter bag only when explicitly enabled.
-- Unlike the old behavior, MANAGE = 1 and GIVE = 0 really removes previously
-- installed starter-bag assignments.
DELETE FROM playercreateinfo_item
WHERE itemid = @STARTER_BAG_ITEM_ID
  AND @MANAGE_STARTER_BAG = 1;

INSERT INTO playercreateinfo_item (race, `class`, itemid, amount)
SELECT
    race,
    `class`,
    @STARTER_BAG_ITEM_ID,
    1
FROM tmp_charter_starter_combinations
WHERE @MANAGE_STARTER_BAG = 1
  AND @GIVE_STARTER_BAG = 1;


-- =====================================================================
-- 7. VERIFICATION SUMMARY
-- =====================================================================

SET @EXPECTED_BAG_ASSIGNMENTS :=
    CASE
        WHEN @MANAGE_STARTER_BAG = 0 THEN NULL
        WHEN @GIVE_STARTER_BAG = 1 THEN @EXPECTED_STARTER_ASSIGNMENTS
        ELSE 0
    END;

SELECT
    @QUEST_XP_RATE AS configured_quest_xp_rate,
    @START_LEVEL AS start_level,
    @TARGET_LEVEL AS target_level,
    @MIN_ACCEPT_LEVEL AS minimum_accept_level,
    @MAX_ACCEPT_LEVEL AS maximum_accept_level,
    @QUEST_REWARD_XP AS stored_quest_reward_xp,
    CEIL(@QUEST_REWARD_XP * @QUEST_XP_RATE) AS expected_effective_quest_xp;

SELECT
    (SELECT COUNT(*) FROM item_template
        WHERE entry = @CHARTER_ITEM_ID) AS charter_items,
    (SELECT COUNT(*) FROM quest_template
        WHERE entry = @CHARTER_QUEST_ID) AS charter_quests,
    (SELECT COUNT(*) FROM creature_template
        WHERE entry = @REGISTRAR_NPC_ID) AS registrar_templates,
    (SELECT COUNT(*) FROM creature
        WHERE id = @REGISTRAR_NPC_ID) AS registrar_spawns,
    @EXPECTED_REGISTRAR_SPAWNS AS expected_registrar_spawns,
    (SELECT COUNT(*) FROM creature_questrelation
        WHERE id = @REGISTRAR_NPC_ID
          AND quest = @CHARTER_QUEST_ID) AS quest_starter_relations,
    (SELECT COUNT(*) FROM creature_involvedrelation
        WHERE id = @REGISTRAR_NPC_ID
          AND quest = @CHARTER_QUEST_ID) AS quest_finisher_relations,
    (SELECT COUNT(*) FROM playercreateinfo_item
        WHERE itemid = @CHARTER_ITEM_ID) AS charter_starter_assignments,
    @EXPECTED_STARTER_ASSIGNMENTS AS expected_charter_assignments,
    @MANAGE_STARTER_BAG AS bag_management_enabled,
    @GIVE_STARTER_BAG AS bag_grant_enabled,
    (SELECT COUNT(*) FROM playercreateinfo_item
        WHERE itemid = @STARTER_BAG_ITEM_ID) AS bag_starter_assignments,
    @EXPECTED_BAG_ASSIGNMENTS AS expected_bag_assignments;

-- Expected result: INSTALLATION OK.
SELECT
    CASE
        WHEN (SELECT COUNT(*) FROM item_template
              WHERE entry = @CHARTER_ITEM_ID) = 1
         AND (SELECT COUNT(*) FROM quest_template
              WHERE entry = @CHARTER_QUEST_ID) = 1
         AND (SELECT COUNT(*) FROM creature_template
              WHERE entry = @REGISTRAR_NPC_ID) = 1
         AND (SELECT COUNT(*) FROM creature
              WHERE id = @REGISTRAR_NPC_ID) = @EXPECTED_REGISTRAR_SPAWNS
         AND (SELECT COUNT(*) FROM creature_questrelation
              WHERE id = @REGISTRAR_NPC_ID
                AND quest = @CHARTER_QUEST_ID) = 1
         AND (SELECT COUNT(*) FROM creature_involvedrelation
              WHERE id = @REGISTRAR_NPC_ID
                AND quest = @CHARTER_QUEST_ID) = 1
         AND (SELECT COUNT(*) FROM playercreateinfo_item
              WHERE itemid = @CHARTER_ITEM_ID) = @EXPECTED_STARTER_ASSIGNMENTS
         AND (
              @MANAGE_STARTER_BAG = 0
              OR (SELECT COUNT(*) FROM playercreateinfo_item
                  WHERE itemid = @STARTER_BAG_ITEM_ID) = @EXPECTED_BAG_ASSIGNMENTS
         )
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
   OR (@MANAGE_STARTER_BAG = 1 AND itemid = @STARTER_BAG_ITEM_ID)
GROUP BY race, `class`, itemid
HAVING COUNT(*) > 1;


-- =====================================================================
-- 8. CLEANUP
-- =====================================================================

DROP TEMPORARY TABLE IF EXISTS tmp_charter_item;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_npc;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_quest;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_starter_combinations;
DROP TEMPORARY TABLE IF EXISTS tmp_charter_spawns;
