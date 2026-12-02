# SpellStyler Changelog

## [Unreleased] - 2026-02-25

Version 0.1.0

Slightly less technical summary:
	- Channeled spells, spells with charges, and off GCD spells should apply cooldown more consistently/correctly.
	- A setting has been added in Icon Settings to flag a spell as off GCD. Please ensure you flag both channeled spells and off gcd spells for correct perforamcne. I have not found a way but Ill double check if that can be identified automatically.

Slightly more technical summary:
- `SPELL_UPDATE_COOLDOWN` no longer fires incorrectly during channeled spells.
- 'SPELL_UPDATE_COOLDOWN' was used to pull spell data for handling when to show the cooldown (helpful for ignoring GCD). Channeled spells are abled to pull data from UnitChannelInfo to the star and stop channeling events are more reliable for displaying cooldowns there. Additionally, channeled spells no longer allow cooldown data to be applied to anything while channeling. This helped resolve 0 duration cooldown data added to random spells. Additionally, 'SPELL_UPDATE_COOLDOWN' events are ignored during channeling for the same reason.
- Spells that are inherently off the GCD (self-buff procs, etc.) now correctly trigger a real cooldown display. Previously, `isOnGCD == nil` was mishandled and these spells could be ignored.
- A setting has been added in Icon Settings to flag a spell as off GCD. Check this for spells that bypass the GCD (e.g. self-buff procs). The spell will be pre-cached as off-GCD from load, so the first cast is tracked correctly without needing to observe it first.

- Channeled spells are handled via "UNIT_SPELLCAST_CHANNEL_STOP" and "UNIT_SPELLCAST_CHANNEL_START". They block all other responses to cooldown handling if not the spell being channeled.
- Spells with charges successfully display cooldown data for each charge because "GetSpellChargeDuration" only returns an object in the "SetCooldown" hook when a charge is on cooldown. That plus, leveraging the "onCooldownDone" callback from a ghost frame using the same cooldown duration and "UNIT_SPELLCAST_CHANNEL_STOP" only firing when the last available charge is spent, will help track if the spell has zero or more charges. This enables the spell to have display in an "available" state, while also displaying the cooldown information.
- Spell off the GCD require the setting to flag them, as well as explicitly looking for nil from "C_Spell.GetSpellCooldown(spellID).isOnGCD" in "SPELL_UPDATE_COOLDOWN". This paired with channeled spells blocking the handling/events ensures that off the gcd spells will still respond correctly when displaying their cooldown information.


Version 0.1.1

Slightly less technical summary:
	Spells with charges should not display the cooldown swipe for GCDs

Slightly more technical summary:
	Updates the spell charge tracking to use the duration object instead of the "start" and "duration" from the hook. This helps ignore GCD because C_Spell.GetSpellChargeDuration(uniqueID) does not account for GCD.

Version 0.1.2
	- fixes issue with the show hide automatiocally depending on combat, for the settings menu

Version 0.2.0

Slightly less techincal summary:
	- Spells that turn into other spells, and spells that reduce the cooldown of spells should now update correctly.
	- settings only require manually flagging off gcd spells. Previous settings that have been removed are now auto detected.

Slightly more technical summary:
	- Only buffs are hooked into the cooldown manager now. All other spells use "SPELL_UPDATE_COOLDOWN", and "UNIT_SPELLCAST_SUCCEEDED" to process all spell tracking.
	- "SPELL_UPDATE_ICON" uses a match on base spell id to process tracking cooldowns for spells that turn into other spells (like avenging crusader into crusader strike)

Version 0.2.1

Slightly less techincal summary:
	- The update button now correctly updates the icon list in the settings menu, and new frames are immediately draggable.
	- Spending a Buff will remove the cooldown timer on the buff and update its view conditions correctly

Slightly more technical summary:
	- UNIT_AURA contains non secret values for the buff that has been removed. Saving the aura instance ID onto the frame allows identifying a match so the buff can have its state updated correctly.

Version 0.2.2

Slightly less techincal summary:
	- Changing talents should auto update
	- Porting should not throw an error

Slightly more technical summary:
	- check for the talent change and update spell id to reload the necessary parts of the addon to respond to changing talents
	- adds a check for having a valid talent spec before doing anything. Porting can cause the spec to be null for a moment that would throw errors

Version 0.2.3

	- Fixed a bug when changing specs that was missed in previous patch

Version 0.2.4

	- Implements the desaturated setting that was not hooked up

Version 0.3.0

Slightly less techincal summary:
	- Buffs should correctly update their icon if they have dynamic icons
	- Spells should correctly update in response to other spells that would reduce their cooldown, specifically when their cooldown is completely reset

Slightly more technical summary:
	- Buffs check the CDM frame to see pull the icon texture to keep it updated on changes
	- Spells had an incorrect check for detecting updates. The condition checks for a less strict difference to determine if the frame should be updated (have its cooldown data reapplied)

Version 0.4.0

Slightly less technical summary:
	- Spell icon updates, spells turning into other spells, spell charges and spell cooldowns should all behave more reliably

Slightly more technical summary:
	- Spells now check for the override spell id to pull the correct cooldown data as well as charges.
	- Spells use the OnShow and and OnHide events for their cooldown frames to more reliaby process valid cooldowns. (SPELL_UPDATE_COOLDOWN and 'OnCooldownDone' are still used as well. SPELL_UDPATE_COOLDOWN reliably detects when a spell have zero remaining charges which works for spell with and without charges)

Version 0.4.1

Slightly less technical summary:
	- Spells no longer need to be tagged as off GCD
	- Buffs should more consistently apply the correct visibility state.
	- Added Settings for status bars to rotate the texture. This should allow for custom textures to better support custom fill directions. Rotating the texture while changing the orientation and fill direction can help. Reach out to me if you have issues.

Slightly more technical summary:
	- Small update to the conditional for off GCD spells results in them no longer needing to be flagged.
	- Buffs for some reason, had some that were unreliable in using the CDM IsShown() for controlling their visibliity. Updated to also consider the presence of an auraInstanceID as an indiication the buff is active.
	- Identified spells that can be off GCD AND have charges. This was not handled correctly. Updates have been made to manually track spell charges only for spells off the GCD. (This assumes those spells can not regain charges outside of the typical cooldown end event on the cooldown frame).
	- Charges now use the "SPELL_UPDATE_CHARGES" event to update the charges text

Version 0.4.2

Slightly less technical summary:
	- Fixed a bug with charges and their display state when spells mutate into other spells

Slightly more technical summary:
	- Updated the condition for hiding spell charges to include the new off gcd manually spell charge tracking nonsense

Version 0.4.3

Slightly less technical summary:
	- Spells now control visibility through the charges rather than the previous convoluted system

Slightly more technical summary:
	- By using SetAlpha on the icon frame, passing the current spell charges, the icon visibility is controlled with better consistency. This speficially solves (among other things) things like: a spell with charges having its cooldown duration reduced beyond the end of the current duration. For example, at 0 avaiable charges of holy shock, 0.5 seconds on the remaining cooldown duration. Casting Shield of the righteous would reduce the cooldown INTO the next charge, completely skippng the "OnCooldownDone" hook that would help determin if a spell could be cast again - thus causing issues with the visibility conditions.
	- Only the icon uses this updated solution and only for the specific icon visibility states that match the capabilities of the SetAlpha solution. This means you could still show the icon only when its unavailable (althought slightly less reliable)

Version 0.4.4

Slightly less technical summary:
	- Spells that dynamically update their cooldown should no longer apply invalid durations
	- Additional updates to ensure spells apply the correct visibility conditions

Slightly more technical summary:
	- Use the OnShow callback of a cooldown frame to validate the duration before applying to the real frame.
	- Apply charges in more methods to ensure the frame can update its visibility conditions in all cases

Version 0.4.5

Slightly less technical summary:
	- Spells properly cache their charges when first loading into the game

Slightly more technical summary:
	- Basically just delayed the spell charge cache upon entering the world

Version 0.4.6
	- Adds glow notifications and reverts a very niche bugfix that actucally caused GCD swipes to show, which is disgusting.

Version 0.4.7
	- Missed a setting for the glow notification menu

Version 0.4.8

Slightly less technical summary:
	- Spells with an active cooldown that would apply the gcd, will just end the cooldown instead (to avoid rendering the gcd)
	- Buffs properly end their duration when the buff is over - instead of reapplying the spell duration (when the buff and spell id's match)

Slightly more technical summary:
	- As a solution for spells with charges, they would attempted to reapply the cooldown after one completes. Its been updated to NOT do that for buff frames, as they should be completely controlled by the hook on the blizzard frame.
	- Uses the curve with elvaluate remaining duration to check if the cooldown that will be applied is equal to the GCD. If thats the case, (only for spells that are activly on cooldown) it will instead just end the cooldown early. This happens as a side affect of accounting for spells that can have their cooldown duration reduced by other spells. In order to keep that working, and ALSO not show the GCD, skipping it by ending the cooldown duration is easiest currently.

Version 0.5.0

Adds global visibility condition for out of combat - to hide icons

Version 0.5.1

Slightly less technical summary:
	- Buff status bars properly show the duration

Slightly more technical summary:
	- Accidently set the inverse values for display state and didnt notice. Oops

Version 1.0.0

	- Buffs are still tracked by the cooldown manager
	- Spells are completely detached from the cooldown manager and you can track any personal spell

Version 1.0.1

	- Updates the way CDM frames are linked to the custom frames to solve an issue with improper updates (buffs appearing to swap positions)
	- Adds an additional event to respond to cooldown updates

Version 1.0.2
	- Update to solve icons swapping positions with eachother on fresh setup
	- Adds color to be applied if a spell cant be cast due to insufficient power - like mana or rage
	- adds a menu for applying settings to multiple icons at once

Version 1.0.3
	- Adds ability to set zoom on texture - helpful for removing borders on bilzzard icons

Version 1.0.4
	- Container working again. Settings accidentally caused an error when headers were added.

Version 1.1.0
	- Addons conditional system
	- reasonable refactor for spell data processing to be more performance in accomodating the conditional system

Version 1.2.0
	- Adds visibility settings based on spell charges
	- Adds override setting to show icons when the settings menu is open despite their original display values
	- Adds an error logging system for a specific obsecure error to collect more data if it continues to happen
	- further updates to the conditional system to ensure values are properly updated

Version 1.3.0
	- Adds conditionals for charges. This system works in conjunction with charge based visibility.

Version 1.2.0
	- Adds condition for "Is buff present"
	- Adds ability to display spell/buff charges as a bar not just a number

Version 1.3.0
	- Adds charge based display and charge based property overrides

Version 1.4.0
	- Adds condition for buff present and statusBar display for spell/buff charges

Version 1.5.0
	- Adds ITEMS to tracking
	- Adds font customization
	- Adds an explicit "on cooldown" into the conditional for "IsSpellUsable"
	- Adds ability to hide the trailing bilng on cooldown swipes

Version 1.6.0
	- Updates the way items are tracked to resolve issues with untracked durations
	- Desaturates the glow animation to allow for proper color application
	- Updates collapsible containers to actually collapse
	- Adds anchor options, to allow for anchoring to other spells/items/buffs or the mouse
	- Adds optional border that renders around the icon frame
	- Updates so that icons and statusBars can properly apply the alpha values from their color selections when the element should be visible
	- Adds conditional for unit health percentage (supports player, focus and target unit ids)
	- Adds ability to hover the mouse over an icon and scroll to increase or decrease the icon size

Version 1.7.0
	- Small updates in the settings UI for fonts. No functionality changes
	- Removed the anchor dropdown settings for the status bar (cooldown bar). You can move the bar anywhere already.
	- Adds a scale setting, so you can change the frame and ALL its components at once
	- Combines some settings submenu sections and renames the titles. The settings were getting out of control and were semantically confusing
	- Adds the ability to track totem durations as a bar. This associates a spell cast to a totem if the totem event occurs within 200ms of a spell cast (and only for a spell flagged for totem tracking). This works for tracking one totem but may be unreliable with more.
	- Updates the conditional property overrides to properly support the "glow notification" option.
	- Adds notification that some conditions may not support temporary property overrides. Only displays for the conditions for which its disable, to give an explination
	- Removed custom label and custom texture from property overrides because its not possible to support those property overrides for conditions that use curves (A blizzard api method for working with secrets) Will need to reimplement a restricted implementation if anyone wants these

Version 1.8.0
	- Updates to the conditional system to better implement glow notification properties for a conditional and unit health conditional evaluations

Version 1.8.1
	- Updates glow notification to not use frame width method that is secret in combat. Caches the value before hand instead.

Version 1.9.0
	- Removes the "update" button, it wasnt clear what it actually did. Its purpose was to resync the settings menu and buff frames but this happens automatically now. It had no other effect.
	- Updates how spell icons are set on load to attempt to be more correct.
	- Updates the override visibility to persist through changes while the settings menu is open

Version 1.10.0
	- Buffs should automatically process totem info if the buff is a totem, as opposed to it having an aura instance ID

Version 1.11.0
	- Updated the way the cooldown manager is hooked into to avoid errors with frame creation and the hooks
	- Updates statemanagement for frame creation and deletion so settings actually persist if you readd a frame
	- Spell Setting sub menu heads have been updated to once again properly apply settings if you drag them onto other icons in the menu

Version 1.11.1
	- Updates the method used to hook into the CDM to prevent unecessary updates that caused issues
	- Updates buff tracking to assume its either a totem or buff since it cant be both
	- Updates the spell settings menu to reflect the totem/buff combo for buffs
	- Adds a setting to disable icon dragging (helpful if you anchor a spell under the mouse)


Version 1.11.2
	- Updates totem tracking again to better handle multiple totems
	- Updates icon border to share visibility with the icon

Vesrion 1.11.3
	- Fixes updating on talent changes
	- Modifies style in the settings menu, only cosmetic
	- Clears totem information upon death to prevent stale states

Version 2.0.0
	- New Aura container system implemented

Version 2.0.1
	- Updates to add spell and aura to be more reliable
	- Updates the settings menu dropdowns for aura visibility on the icon and status bars to offer only values that can be controlled
	- Adds input for auras to flag which specs the aura should be enabled for. "Disable" button at the top turn it off for all specs and removes it from the settings menu. Removing all checkboxes keeps it in the settings menu but disables it. Essentially both have the same outcome.
	- Corrects some issues with conditionals that should help with a few bugs. These still will not work with auras due to the new system.
	- Updates so that modifications to the aura in the settings menu should no longer require manually reloading for settings to take affect
	- Updates so aura frame to NOT unintentionally display when moving between portals, zones, ect.
	- Spells that changes into other spells should more reliably display the correct cooldown. Added additional event registration to ensure proper response, and updates the way the correct cooldown duration is choosen to apply to the frame

Version 2.0.2
	- Updates Add spells to properly add items.
	- Updates auras to properly disable during vehicles, like flight paths or other similar things

Version 2.0.3
	- Updates one of the events to only update auras when registering the event when out of combat
	- Updates the database so previously existing buffs should now contain information of which spec they should be enabled for. Defaults to the current spec if the association was missing
	- Updates auras to enable adding additional spell id without needing to reload. Also updates to not need a reload if you toggle "Is NPC debuff for target"

Version 2.0.4
	- Updates spelsl again to properly track the current override spell. All references to the active/override spell are referenced right when the value is used, isntead of caching the value. This prevents multiple methods at the same time overwriting the spellID to be used to an incorrect state.
	- Updates the statusBar and charge bar for auras to properly implement some of the settings that werent taking affect - fill/empty and direction.
	- Updates aura cooldowns to update the text size, color and placement correctly.
	- Updates the method that refreshes aura settings and data to be protected when in combat. This should prevent the auras from becoming stale or incorrect.
	- Adds a button in the settings menu to manually update auras. This include a tooltip that shows if you are in combat or not when trying to click. This is just a temporary solution. Please report any issues if you find yourself needing to use this button.

Version 2.0.5
	- Updates the check to use "are uaras secret" instead of "Is the player in combat" to allow for aura updates without exploding everything

Version 2.0.6
	- Updates to prevent duplicate frames from being create for auras when "entering the world" which can happen more than just logging in or reloading.
	- Updates aura creating when swapping specs

Version 2.1.0
	- Enabled tracking items by slot
	- Adds a few preexisting game textures to use for custom texture selection. Can add more but there are 2.2 million so were starting small.
	- Enabled settings a custom texture when the game registers an icon update for a spell - you can set one custom texture for the base and over when overwritten

Version 2.1.1
	- Auras are draggable again
	- Fixed a bug that prevented items from updating their cooldowns on death - specific for some trinkets

Version 2.2.0
	- Adds full control over the aura filters and unit types to track
	- Updates the settigns menu for auras to have the aura specific config in its own section
	- Updates spell tracking to account for specialization differences in baseSpellID - this should make base vs override identification better, including better application for the custom textures for base and override
	- Items should track  regardless of which tier is used, like for health potiions

Version 2.2.1
	- Updates the database migration for the updates to auras to properly set the defaults for the new state management
	- Update icon dragging to PORPERLY position even when scaled

Version 2.3.0
	- Add spells detect when the spell is already tracked by checking its baseSpellID. All spells that share the same baseSpellID are grouped and controlled by one settings object.
	- The settings menu displays the current spells icon and name, which can change when the spell is overwritten or  becomes a different spell. This is just a visual update
	- The custom icon texture settings have been updated. Instead of base and override, it now provides a dropdown list of the known spell ID's that share the same baseSpellID. Choosing a spell will allow you to set a specific icon texture and color when the active spells matches.
	- The settigns menu has been updated so that when settings custom textures, a second preview page exists the contains any custom texture a user has added. The values are populated by scaning the entries for the current class and adding to a persistent database. To add more from other classes, simple log into those classes and the preexisting custom texture will be populated.
	- Items are now enabled for conditional properties. The settings allowed for applying conditions but they previsouly did not take affect
	- Warlock Healthstones not track correctly. The item can only be used once in combat. The cooldown beging after leaving combat. I reccomend pairing the healstones with a conditional that sets the icon desaturated when unable to use. Create a conditional, choose type "IsSpellUsable" and choose "unable". In the settings for the item, add a conditional, choose the condition you created. Add a property and choose "Set desaturdated" and click the checkbox.

Version 2.3.1
	- Ensures the database for textures is persistent across characters

Version 2.3.2
	- readdes icon alpha setting that wasnt being applied

Version 2.3.3
	- Updates to always pull active spell from the base. This ensures changing talents will keep the spell functional (for spells that can transform into other spells)

Version 3.0.0
	- Adds a view to show existing disabled tracker values. This view allows you to premenantly delete from the database or, reenable. There are notifications when the disabled entry finds a match with another entry. These matches compare any of the associated spells between the two entries. Its a notification to help you determine which entry is the correct to keep, and which you may choose to delete.
	- The Add spells menu now suggested more spells, BUT givens a warning if you are already tracking a variation for a given spell. One tracker should handle all variations/associations for a given spell. Some of the tooltip messages are update as well when trying to add entries that are already tracked in some manner.
	- Updates in the settings menu. Some sub menu header titles have changed to be a bit more semantic. The entry icon and title are moved into a separate container at the top of the menu. The list of "enabled for" spell entries has been moved into the icon settings sub menu. The reset and disable button have been moved to the bottom of the settings menu. Both buttons now include a confirmation popup so you dont accidentally click them.
	- For spells, any known spell ID's that share the same base spell ID are permenantly added into the settings. A list displays in the icon settings for the spell, which allows you to flag if the spell should be tracked when its currently value IS one of the spell IDs in that list. Unchecking all leaves the entry in the settings menu, but you can click the disable button at the bottom if you want to fully remove it (it still exists in the database to reenable later if you want).
	- Adds profiles. You can choose between a profile for your current specialization OR a profile per talent loadout. Changing talent loadouts automatically applies the selected loadout if you choose that version of profile application. You can add and delete profiles. Deleting a profile that is used will cause that selection to revert to the "default" profile
	- Adds templates. For spells, items and auras, you can save the configuration to a template to make applying that config to another entry. Some values are excluded from the copy, such as position, data specific to the tracker type like spell ID and textures for specific spellIDs.
	- Items have been updated to more accurately track item count.
	- Items that have different quality (like health pots) now track all quality levels. They also display a quality emblem on the tracker frame. As you run out of a higher quality, the emblem will change and the stack count will update to the lower quantity if you have them in your bag. (Id reccomend a macro of sorts to use whichever quality healthpot you have)

Version 3.0.1
	- Items can not use "isActive" check in combat after patch changes. Updated to ensure item cooldown tracking and visbility continues to work again as it did before.
	- Links the item quality emblem to the icons visibility instead of being separate.

Version 3.1.0
	- Only creates valid items
	- Doubles the even batching time to reduce computation for frame event handling (performance update)
	- Updates callback for responding to spell charge changes to improve performance
	- Hides item stack text when the value is 0
	- Updates quality emblem texture to share its icon visibility state (thought it already worked this way, but it seemed to have not accounted for the item not being in the bag at all)
	- Updates frame creating to not throw an error on invalid items if they somehow slip through the other validation check
	- Adds more item state normalization to account for older state configurations and to ensure proper data structures so items are considered valid and dont throw errors when creating the tracker frames.

Version 3.2.0
	- Additional performance updates - reduces the number of API calls when processing even for tracked values and changes the events used for tracking item quality and count.
	- Adds an additional status bar property that was needed to provided the intended full control for direction of the progress animation
	- The add spells menu no longer distinguishes between direct or associated matches - if the spell or its override/base is tracked, it cant be duplicate added. (The only difference being the info in the tooltip)

Version 3.2.1
	- Updates the add spells to disable adding a spell that is not known
	- Updates the database normalization to properly set state for new characters

Version 3.2.2
	- Updates spells with charges to properly apply/update tracking information in response to other spells casts. Such as one spell giving a charge or reducing cooldown of another spell that has charges.
	- Updates Items to properly apply cooldown information in response to other casts. For example, if you have two on use trinkets, now the trinket that was not cast will show its cooldown that takes effect when you have two on use trinkets.

Version 3.2.3
	- Updates dragging for auras to no longer anchor to the UIPArent. Behaves the exact same. Another quirky api update from blizzard.
	- Removes auras from the conditionals since they are no longer supported.

Version 3.2.4
	- Updates auras to set a proper default for icon display state so the setting is prepopulated in the menu after creating
	- Updates aura filter formatting to disallow invalid values

Version 3.3.0
	- Subtle updates to the disabled menu rendering
	- Revamp of the multi-icon settings menu. Instead of attempting to apply every setting to every tracker type, the clone system now uses the tracker definitions to copy only compatible settings:
		- Templates can be created from a tracker type. In the new "Clone Settings" menu, any pre-existing template can be selected, then applied to one or more tracker targets.
		- The source can be a template or an existing tracker value. Both support copying all settings or a partial selection of settings.
		- Only settings applicable to the target tracker type are copied. Tracker identity, position, sound settings, spell/item associations, conditional overrides, notes, and other values unique to the tracker are not transferred.
	- Updates the help menu information
	- New feature: sounds
		- Add a custom sound to spell and item tracker variations with triggers for On Cast or On Charge Gain/Cooldown Complete.
		- Configure the playback delay and audio channel.
		- Custom sound paths are saved account-wide and can be selected from a searchable sound picker.
		- Search the generated sound library by spell name or spell ID without scanning the entire library.
		- Preview sounds directly from the picker, including sounds currently muted by SpellStyler.
		- Add associated spell sounds and additional sound IDs to the tracker-level mute list, with hold-to-preview controls.
		- The pre-built library is generated by processing the game data files.

Version 3.3.1
	- Updates cooldown bling and desaturation on cooldown settings

Version 3.3.2
	- Updates a few additional settings that were not working as expected

Version 3.3.3
	- Resolves an error that occurs if you enter too large of a number for a sound file
	- Removes a script handle on cooldown frames thats no longer allowed in 12.1.7 (no functional impact)
	- Updates auras to properly apply status bar direction settings