<#
.SYNOPSIS
    Generiert Data\RecipeSources.lua für Yellow-Pages aus der offenen Classic-Datenbank
    (Thumbkin/MissingTradeSkillsList_Classic auf GitHub).
.DESCRIPTION
    Lädt skills, items, npcs, zones, quests, objects und factions herunter,
    gleicht alle IDs aus Data\RecipeCatalog.lua ab und schreibt kompakte
    DE/EN-Quellenangaben (Lehrer, Händler + Zone, Drop + Zone, Quest, Ruf)
    in Data\RecipeSources.lua.
#>

$ErrorActionPreference = "Stop"

$RepoRoot   = Split-Path -Parent $PSScriptRoot
$CatalogLua = Join-Path $RepoRoot "Data\RecipeCatalog.lua"
$OutputLua  = Join-Path $RepoRoot "Data\RecipeSources.lua"
$BaseUrl    = "https://raw.githubusercontent.com/Thumbkin/MissingTradeSkillsList_Classic/master/data"

Write-Host "[YP-Dev] Lese Rezept-IDs aus Data\RecipeCatalog.lua..." -ForegroundColor Cyan
$catalogIds = [System.Collections.Generic.HashSet[int]]::new()
foreach ($line in [System.IO.File]::ReadLines($CatalogLua)) {
    if ($line -match '^YellowPages\.RecipeCatalog\[(\d+)\]') {
        [void]$catalogIds.Add([int]$Matches[1])
    }
}
Write-Host "  -> $($catalogIds.Count) Rezepte im Katalog gefunden."

function Fetch-MtslFile($name) {
    $url = "$BaseUrl/$name.lua"
    Write-Host "[YP-Dev] Lade $name.lua..." -ForegroundColor DarkCyan
    return (Invoke-RestMethod -Uri $url -TimeoutSec 30) -split "`r?`n"
}

function Parse-IdNameZoneTable($lines, $entryIndent = "\t") {
    $map = @{}
    $curId = $null
    $inName = $false
    $en = $null; $de = $null; $zoneId = $null; $repId = $null; $minRep = $null
    $inDrops = $false; $inVendors = $false; $inQuests = $false; $inObjects = $false
    $drops = @(); $vendors = @(); $quests = @(); $objects = @()
    $worldDrop = $false; $dropMinLvl = $null; $dropMaxLvl = $null
    $fInd = $entryIndent + "\t"
    $nInd = $entryIndent + "\t\t"

    foreach ($rawLine in $lines) {
        # Normalisiere 4-Leerzeichen-Einrückung (z.B. in npcs.lua) auf Tabs
        $l = $rawLine
        if ($l -match '^((?:    )+)(.*)$') {
            $l = ("`t" * ($Matches[1].Length / 4)) + $Matches[2]
        }
        if ($l -eq "$entryIndent{") {
            $curId = $null; $en = $null; $de = $null; $zoneId = $null
            $repId = $null; $minRep = $null; $worldDrop = $false; $dropMinLvl = $null; $dropMaxLvl = $null
            $drops = @(); $vendors = @(); $quests = @(); $objects = @()
            $inName = $false; $inDrops = $false; $inVendors = $false; $inQuests = $false; $inObjects = $false
        }
        elseif ($l -match "^$fInd\[`"id`"\] = (\d+),") {
            $curId = [int]$Matches[1]
        }
        elseif ($l -match "^$fInd\[`"zone_id`"\] = (\d+),") {
            $zoneId = [int]$Matches[1]
        }
        elseif ($l -match "^$fInd\[`"reputation`"\] = (\d+),") {
            $repId = [int]$Matches[1]
        }
        elseif ($l -match "^$fInd\[`"min_reputation`"\] = (\d+),") {
            $minRep = [int]$Matches[1]
        }
        elseif ($l -match "^$fInd\[`"world_drop`"\]") {
            $worldDrop = $true
        }
        elseif ($l -match "^$fInd\[`"name`"\] = \{") { $inName = $true }
        elseif ($inName -and $l -eq "$fInd},") { $inName = $false }
        elseif ($inName -and $l -match "^$nInd\[`"English`"\] = `"(.+)`",") { $en = $Matches[1] }
        elseif ($inName -and $l -match "^$nInd\[`"German`"\] = `"(.+)`",") { $de = $Matches[1] }
        elseif ($l -match "^$fInd\[`"drops`"\] = \{") { $inDrops = $true }
        elseif ($inDrops -and $l -eq "$fInd},") { $inDrops = $false }
        elseif ($inDrops -and $l -match '^\t+\["min_xp_level"\] = (\d+),') { $dropMinLvl = [int]$Matches[1]; $worldDrop = $true }
        elseif ($inDrops -and $l -match '^\t+\["max_xp_level"\] = (\d+),') { $dropMaxLvl = [int]$Matches[1]; $worldDrop = $true }
        elseif ($inDrops -and $l -match '^\t+(\d+),') { $drops += [int]$Matches[1] }
        elseif ($l -match "^$fInd\[`"vendors`"\] = \{") { $inVendors = $true }
        elseif ($inVendors -and $l -eq "$fInd},") { $inVendors = $false }
        elseif ($inVendors -and $l -match '^\t+(\d+),') { $vendors += [int]$Matches[1] }
        elseif ($l -match "^$fInd\[`"quests`"\] = \{") { $inQuests = $true }
        elseif ($inQuests -and $l -eq "$fInd},") { $inQuests = $false }
        elseif ($inQuests -and $l -match '^\t+(\d+),') { $quests += [int]$Matches[1] }
        elseif ($l -match "^$fInd\[`"objects`"\] = \{") { $inObjects = $true }
        elseif ($inObjects -and $l -eq "$fInd},") { $inObjects = $false }
        elseif ($inObjects -and $l -match '^\t+(\d+),') { $objects += [int]$Matches[1] }
        elseif ($l -eq "$entryIndent}," -and $curId) {
            $map[$curId] = [PSCustomObject]@{
                id = $curId; en = $en; de = ($de ? $de : $en); zoneId = $zoneId
                repId = $repId; minRep = $minRep; worldDrop = $worldDrop
                dropMinLvl = $dropMinLvl; dropMaxLvl = $dropMaxLvl
                drops = $drops; vendors = $vendors; quests = $quests; objects = $objects
            }
            $curId = $null
        }
    }
    return $map
}

$zones    = Parse-IdNameZoneTable (Fetch-MtslFile "zones") "`t"
$npcs     = Parse-IdNameZoneTable (Fetch-MtslFile "npcs") "`t"
$factions = Parse-IdNameZoneTable (Fetch-MtslFile "factions") "`t"
$quests   = Parse-IdNameZoneTable (Fetch-MtslFile "quests") "`t"
$objects  = Parse-IdNameZoneTable (Fetch-MtslFile "objects") "`t"
$items    = Parse-IdNameZoneTable (Fetch-MtslFile "items") "`t`t"

function Format-Zone($zId, $lang) {
    if ($zId -and $zones.ContainsKey($zId)) {
        return ($lang -eq "de") ? $zones[$zId].de : $zones[$zId].en
    }
    return $null
}

function Format-NpcList($npcIds, $lang, $max = 2) {
    $parts = @()
    foreach ($nid in $npcIds) {
        if ($npcs.ContainsKey($nid)) {
            $n = $npcs[$nid]
            $nName = ($lang -eq "de") ? $n.de : $n.en
            $zName = Format-Zone $n.zoneId $lang
            $parts += ($zName ? "$nName ($zName)" : $nName)
            if ($parts.Count -ge $max) { break }
        }
    }
    if ($npcIds.Count -gt $max -and $parts.Count -gt 0) {
        return ($parts -join ", ") + " (+$($npcIds.Count - $max))"
    }
    return ($parts -join ", ")
}

# Skills parsen (eingerückt mit \t\t{ ... \t\t}, unter ["Profession"] = {)
$skillLines = Fetch-MtslFile "skills"
$sourcesOut = [System.Collections.Generic.SortedDictionary[int, hashtable]]::new()

$curId = $null; $specialAction = $null
$inTrainers = $false; $inItems = $false; $inQuests = $false; $inObjects = $false; $inDrops = $false
$trainers = @(); $itemIds = @(); $sQuests = @(); $sObjects = @(); $sDrops = @()
$repId = $null

foreach ($l in $skillLines) {
    if ($l -match '^\t\t\{$') {
        $curId = $null; $specialAction = $null; $repId = $null
        $trainers = @(); $itemIds = @(); $sQuests = @(); $sObjects = @(); $sDrops = @()
        $inTrainers = $false; $inItems = $false; $inQuests = $false; $inObjects = $false; $inDrops = $false
    }
    elseif ($l -match '^\t\t\t\["id"\] = (\d+),') { $curId = [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["special_action"\] = "(.+)",') { $specialAction = $Matches[1] }
    elseif ($l -match '^\t\t\t\["reputation"\] = (\d+),') { $repId = [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["trainers"\] = \{') { $inTrainers = $true }
    elseif ($inTrainers -and $l -match '^\t\t\t\},') { $inTrainers = $false }
    elseif ($inTrainers -and $l -match '^\t+(\d+),') { $trainers += [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["items"\] = \{') { $inItems = $true }
    elseif ($inItems -and $l -match '^\t\t\t\},') { $inItems = $false }
    elseif ($inItems -and $l -match '^\t+(\d+),') { $itemIds += [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["quests"\] = \{') { $inQuests = $true }
    elseif ($inQuests -and $l -match '^\t\t\t\},') { $inQuests = $false }
    elseif ($inQuests -and $l -match '^\t+(\d+),') { $sQuests += [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["objects"\] = \{') { $inObjects = $true }
    elseif ($inObjects -and $l -match '^\t\t\t\},') { $inObjects = $false }
    elseif ($inObjects -and $l -match '^\t+(\d+),') { $sObjects += [int]$Matches[1] }
    elseif ($l -match '^\t\t\t\["drops"\] = \{') { $inDrops = $true }
    elseif ($inDrops -and $l -match '^\t\t\t\},') { $inDrops = $false }
    elseif ($inDrops -and $l -match '^\t+(\d+),') { $sDrops += [int]$Matches[1] }
    elseif ($l -match '^\t\t\},' -and $curId) {
        if ($catalogIds.Contains($curId)) {
            $deSrc = $null; $enSrc = $null

            if ($itemIds.Count -gt 0 -and $items.ContainsKey($itemIds[0])) {
                $it = $items[$itemIds[0]]
                if ($it.repId -and $factions.ContainsKey($it.repId)) {
                    $fDe = $factions[$it.repId].de; $fEn = $factions[$it.repId].en
                    $vDe = ($it.vendors.Count -gt 0) ? (" — " + (Format-NpcList $it.vendors "de" 1)) : ""
                    $vEn = ($it.vendors.Count -gt 0) ? (" — " + (Format-NpcList $it.vendors "en" 1)) : ""
                    $deSrc = "Ruf: $fDe$vDe"
                    $enSrc = "Reputation: $fEn$vEn"
                } elseif ($it.vendors.Count -gt 0) {
                    $deSrc = "Händler: " + (Format-NpcList $it.vendors "de" 2)
                    $enSrc = "Vendor: " + (Format-NpcList $it.vendors "en" 2)
                } elseif ($it.quests.Count -gt 0 -and $quests.ContainsKey($it.quests[0])) {
                    $q = $quests[$it.quests[0]]
                    $zDe = Format-Zone $q.zoneId "de"; $zEn = Format-Zone $q.zoneId "en"
                    $deSrc = "Quest: $($q.de)" + ($zDe ? " ($zDe)" : "")
                    $enSrc = "Quest: $($q.en)" + ($zEn ? " ($zEn)" : "")
                } elseif ($it.drops.Count -gt 0) {
                    $deSrc = "Drop: " + (Format-NpcList $it.drops "de" 2)
                    $enSrc = "Drop: " + (Format-NpcList $it.drops "en" 2)
                } elseif ($it.objects.Count -gt 0 -and $objects.ContainsKey($it.objects[0])) {
                    $o = $objects[$it.objects[0]]
                    $zDe = Format-Zone $o.zoneId "de"; $zEn = Format-Zone $o.zoneId "en"
                    $deSrc = "Objekt: $($o.de)" + ($zDe ? " ($zDe)" : "")
                    $enSrc = "Object: $($o.en)" + ($zEn ? " ($zEn)" : "")
                } elseif ($it.worldDrop) {
                    $lvlTxt = ($it.dropMinLvl -and $it.dropMaxLvl) ? " (Lvl $($it.dropMinLvl)-$($it.dropMaxLvl))" : ""
                    $deSrc = "Welt-Drop$lvlTxt"
                    $enSrc = "World Drop$lvlTxt"
                }
            }
            elseif ($sQuests.Count -gt 0 -and $quests.ContainsKey($sQuests[0])) {
                $q = $quests[$sQuests[0]]
                $zDe = Format-Zone $q.zoneId "de"; $zEn = Format-Zone $q.zoneId "en"
                $deSrc = "Quest: $($q.de)" + ($zDe ? " ($zDe)" : "")
                $enSrc = "Quest: $($q.en)" + ($zEn ? " ($zEn)" : "")
            }
            elseif ($sDrops.Count -gt 0) {
                $deSrc = "Drop: " + (Format-NpcList $sDrops "de" 2)
                $enSrc = "Drop: " + (Format-NpcList $sDrops "en" 2)
            }
            elseif ($sObjects.Count -gt 0 -and $objects.ContainsKey($sObjects[0])) {
                $o = $objects[$sObjects[0]]
                $zDe = Format-Zone $o.zoneId "de"; $zEn = Format-Zone $o.zoneId "en"
                $deSrc = "Objekt: $($o.de)" + ($zDe ? " ($zDe)" : "")
                $enSrc = "Object: $($o.en)" + ($zEn ? " ($zEn)" : "")
            }
            elseif ($trainers.Count -gt 0) {
                $deSrc = "Berufslehrer"
                $enSrc = "Profession Trainer"
            }
            elseif ($specialAction -eq "auto learned") {
                $deSrc = "Automatisch beim Erlernen des Berufs"
                $enSrc = "Learned automatically with profession"
            }

            if ($deSrc) {
                $sourcesOut[$curId] = @{ de = $deSrc; en = $enSrc }
            }
        }
        $curId = $null
    }
}

function Esc($s) {
    return ($s -replace '\\', '\\\\' -replace '"', '\"')
}

$sb = [System.Text.StringBuilder]::new()
[void]$sb.AppendLine("--[[")
[void]$sb.AppendLine("    Yellow-Pages: Data\RecipeSources.lua")
[void]$sb.AppendLine("    Automatisch generiert durch DevTools\UpdateRecipeSources.ps1")
[void]$sb.AppendLine("    Quellen-Datenbank (Lehrer, Händler, Drops, Quests, Ruf) für Rezepte ohne Handwerker.")
[void]$sb.AppendLine("--]]")
[void]$sb.AppendLine("")
[void]$sb.AppendLine("YellowPages = YellowPages or {}")
[void]$sb.AppendLine("YellowPages.RecipeSources = YellowPages.RecipeSources or {}")
[void]$sb.AppendLine("")

foreach ($kv in $sourcesOut.GetEnumerator()) {
    $deEsc = Esc $kv.Value.de
    $enEsc = Esc $kv.Value.en
    [void]$sb.AppendLine("YellowPages.RecipeSources[$($kv.Key)] = { de = `"$deEsc`", en = `"$enEsc`" }")
}

[System.IO.File]::WriteAllText($OutputLua, $sb.ToString(), [System.Text.UTF8Encoding]::new($false))
Write-Host "[YP-Dev] Fertig! $($sourcesOut.Count) Rezept-Quellen nach Data\RecipeSources.lua geschrieben." -ForegroundColor Green
