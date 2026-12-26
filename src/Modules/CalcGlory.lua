-- Passive Glory accrues independently for each enabled skill. Keep the two
-- periodic sources separate so that the average rate doesn't imply a smooth refill.
local glory = {}
local format = string.format

-- Start just after a pulse. Shared one- and two-second gains count once.
function glory.refill(cost, one, two)
	if cost <= 1e-9 then return 0, 0 end
	local cycle = 2 * one + two
	if cycle <= 0 then return end
	local full = math.max(0, math.ceil(cost / cycle - 1e-9) - 1)
	local seconds = 2 * full + (full * cycle + one >= cost - 1e-9 and 1 or 2)
	return seconds, one == 0 and seconds / 2 or seconds
end

function glory.calculate(skill)
	-- During setup some entries only have a granted effect, without a stat set.
	local set = skill.activeEffect.statSet
	if not set or not skill.skillModList or (set.skillFlags and set.skillFlags.disable) then return end
	local mods, cfg = skill.skillModList, skill.skillCfg
	local required = calcLib.val(mods, "GloryRequired", cfg)
	if required <= 0 then return end
	local generation = math.max(0, calcLib.mod(mods, cfg, "GloryGeneration"))
	local baseOne = mods:Sum("BASE", cfg, "GloryPerSecond")
	local baseTwo = mods:Sum("BASE", cfg, "GloryPerTwoSeconds")
	local one, two = baseOne * generation, baseTwo * generation
	local cycle = 2 * one + two
	local seconds, ticks = glory.refill(required, one, two)
	local refund = 0
	if glory.targets[skill.activeEffect.grantedEffect.id] and not mods:Flag(cfg, "DisableBannerRefund") then
		local scale = mods:Flag(cfg, "UnscaledBannerRefund") and 1 or generation
		refund = math.min(100, math.max(0, mods:Sum("BASE", cfg, "BannerExpiryRefund") * scale))
	end
	local replaceSeconds, replaceTicks = glory.refill(required * (1 - refund / 100), one, two)
	return {
		refundPercent = refund, replaceSeconds = replaceSeconds, replaceTicks = replaceTicks,
		required = required, generation = generation, baseOne = baseOne, baseTwo = baseTwo,
		one = one, two = two, passive = cycle / 2, seconds = seconds, ticks = ticks,
		capacity = required * (mods:Flag(cfg, "DoubleGloryCapacity") and 2 or 1),
	}
end

-- Uses per passive tick let the optimizer enforce an upper bound on ticks
-- with its normal minimum checks. Missing skills and no regen both give zero.
glory.targets = { DefianceBannerPlayer = 2, WarBannerPlayer = 4, DreadBannerPlayer = 4 }
glory.replacementTargets = { DefianceBannerPlayer = 1, WarBannerPlayer = 2, DreadBannerPlayer = 2 }
local function timing(seconds, ticks)
	return seconds and format("%ds / %dt", seconds, ticks) or "No refill"
end
local function gainBreakdown(r)
	local lines = {
		format("%.2f x 2 = %.2f ^8(one-second gains)", r.one, 2 * r.one),
		format("+ %.2f ^8(extra gain every two seconds)", r.two),
		format("= %.2f Glory per 2s ^8(%.3f per second on average)", 2 * r.one + r.two, r.passive),
	}
	if r.one > 0 and r.two > 0 then
		table.insert(lines, format("First tick %.2f, second tick %.2f ^8(repeats every 2s)", r.one, r.one + r.two))
	end
	return lines
end

function glory.bannerRates(player)
	local output = player.output
	if player.breakdown then player.breakdown.BannerGloryTotal = nil end
	output.BannerGloryPulse, output.BannerGloryOne, output.BannerGloryTotal, output.BannerGloryAverage = nil, nil, nil, nil
	-- Measure outgoing magnitude even when the player is outside the banners.
	-- Use the same source modifiers as the ally aura export in CalcPerform.
	local db = player.modDB
	local allies = db and not (db:Flag(nil, "SelfAurasCannotAffectAllies") or db:Flag(nil, "SelfAurasOnlyAffectYou") or db:Flag(nil, "SelfAuraSkillsCannotAffectAllies"))
	local rates = {}
	for id in pairs(glory.targets) do
		output[id .. "UsesPerTick"] = 0
		output[id .. "ReplacementUsesPerTick"] = 0
		output[id .. "ReplacementRefillSeconds"] = nil
		output[id .. "RefundPercent"] = nil
		if player.breakdown then player.breakdown[id .. "RefillSeconds"] = nil end
		output[id .. "GloryRegen"] = nil
		output[id .. "GloryCost"] = nil
		output[id .. "RefillSeconds"] = nil
		output[id .. "GloryTotal"] = nil
		if player.breakdown then player.breakdown[id .. "GloryTotal"] = nil end
		output[id .. "AllyMagnitude"] = nil
	end
	for _, skill in ipairs(player.activeSkillList) do
		local id = skill.activeEffect.grantedEffect.id
		if glory.targets[id] then
			local r = glory.calculate(skill)
			if r then
				local magnitude = allies and calcLib.mod(skill.skillModList, skill.skillCfg, "Magnitude", "AuraEffect", "BuffEffect") or 0
				output[id .. "AllyMagnitude"] = math.max(output[id .. "AllyMagnitude"] or 0, magnitude * 100)
				local key = id .. "UsesPerTick"
				local rate = r.ticks and 1 / r.ticks or 0
				if rate >= output[key] then
					output[key] = rate
					rates[id] = r
					-- Finite value above one represents an instant refill in minimum checks.
					output[id .. "ReplacementUsesPerTick"] = r.replaceTicks == 0 and 2 or r.replaceTicks and 1 / r.replaceTicks or 0
					output[id .. "ReplacementRefillSeconds"] = r.replaceSeconds
					output[id .. "RefundPercent"] = r.refundPercent
					if player.breakdown then
						player.breakdown[id .. "RefillSeconds"] = {
							format("Fresh from empty   %s", timing(r.seconds, r.ticks)),
							format("Replace active banner   %s", timing(r.replaceSeconds, r.replaceTicks)),
							format("Estimated immediate refund   %.2f Glory (%.2f%%)", r.required * r.refundPercent / 100, r.refundPercent),
							"Refund model can be changed in Configuration. Times start just after a pulse.",
						}
					end
					output[id .. "GloryRegen"] = r.passive
					output[id .. "GloryCost"] = r.required
					output[id .. "RefillSeconds"] = r.seconds or 0
					output[id .. "GloryTotal"] = 2 * r.one + r.two
				end
			end
		end
	end
	local total, count = 0, 0
	for id in pairs(glory.targets) do
		local magnitude = output[id .. "AllyMagnitude"]
		if magnitude then total, count = total + magnitude, count + 1 end
	end
	output.BannerCount = count
	output.BannerAllyMagnitude = count > 0 and total / count or nil
	-- Only show a shared breakdown when every banner has the same cadence.
	local common
	for _, r in pairs(rates) do
		if common and (common.one ~= r.one or common.two ~= r.two) then
			if player.breakdown then
				for id, rate in pairs(rates) do player.breakdown[id .. "GloryTotal"] = gainBreakdown(rate) end
			end
			return
		end
		common = r
	end
	if common then
		if player.breakdown then player.breakdown.BannerGloryTotal = gainBreakdown(common) end
		output.BannerGloryOne = common.one
		output.BannerGloryPulse = common.two
		output.BannerGloryTotal = 2 * common.one + common.two
		output.BannerGloryAverage = common.passive
	end
end

function glory.apply(skill, output, breakdown)
	local r = glory.calculate(skill)
	if not r then return end
	output.GloryIsBanner = glory.targets[skill.activeEffect.grantedEffect.id] ~= nil
	output.GloryRequired = r.required
	output.GloryCapacity = r.capacity
	output.GloryPerTwoSeconds = r.two > 0 and r.two or nil
	output.GloryRegen = r.passive
	output.GloryRegenTime = r.seconds
	if breakdown then
		breakdown.GloryRegen = {
			format("%.2f x %.3f = %.2f ^8(every two seconds)", r.baseTwo, r.generation, r.two),
			format("%.2f x %.3f = %.2f ^8(every second)", r.baseOne, r.generation, r.one),
			format("= %.3f ^8(average passive Glory per second)", r.passive),
			r.seconds and format("%d ticks in %ds ^8(from empty, just after a tick)", r.ticks, r.seconds) or "No passive generation",
		}
	end
end

function glory.open(build)
	local controls = {}
	local columns = { 18, 199, 249, 316, 383, 465, 534, 612, 710 }
	local function row(y, values, heading)
		for i, text in ipairs(values) do
			local label = heading and "^xE0C080" .. text or text
			table.insert(controls, new("LabelControl"):LabelControl({ "TOPLEFT", nil, "TOPLEFT" }, { columns[i], y, 0, 15 }, label))
		end
	end
	row(28, { "Skill", "Cost", "Scaling", "Each 1s", "Extra / 2s", "Avg / s", "Refund", "Fresh", "Replace" }, true)
	local y = 55
	for _, skill in ipairs(build.calcsTab.mainEnv.player.activeSkillList) do
		local r = glory.calculate(skill)
		if r then
			row(y, {
				skill.activeEffect.grantedEffect.name, format("%g", r.required), format("x%.2f", r.generation),
				r.one > 0 and format("%.2f", r.one) or "-",
				r.two > 0 and format("^x88FFFF%.2f", r.two) or "-",
				format("%.3f", r.passive),
				glory.targets[skill.activeEffect.grantedEffect.id] and format("%.2f%%", r.refundPercent) or "-",
				timing(r.seconds, r.ticks), glory.targets[skill.activeEffect.grantedEffect.id] and timing(r.replaceSeconds, r.replaceTicks) or "-",
			})
			y = y + 24
		end
	end
	if y == 55 then
		return main:OpenMessagePopup("Passive Glory regeneration", "Enable a skill that requires Glory in the active weapon set.")
	end
	row(y + 12, { "Fresh starts empty. Replace assumes the same banner is active. Times show seconds / passive ticks." })
	row(y + 34, { "Estimated expiry refund is applied once. Change scaling in Configuration. Hits and kills are excluded." })
	controls.close = new("ButtonControl"):ButtonControl(nil, { 0, y + 65, 110, 22 }, "Close", function() main:ClosePopup() end)
	return main:OpenPopup(810, y + 102, "Passive Glory regeneration", controls, "close", nil, "close")
end

return glory
