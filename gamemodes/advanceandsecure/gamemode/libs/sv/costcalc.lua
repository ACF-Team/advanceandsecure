MsgN("+ Cost list loaded")

local ST			= SysTime
local NextReqCheck	= ST()
local CostSystem	= ACF.Contraption.CostSystem

AAS.PlyReq = {}

do
	do	-- Functions

		-- Iterates across all entities owned by players and puts the current cost against them (not charged, just limiting)
		function AAS.Funcs.CalcRequisition()
			if ST() < NextReqCheck then return end
			local PlyEnts = {}

			local World = game.GetWorld()
			for _, ent in ents.Iterator() do
				if ent:IsPlayerHolding() then continue end
				if (ent:GetCreationTime() + 5.1) > CurTime() then continue end

				local Owner = ent:CPPIGetOwner()
				if Owner == nil then continue end

				if (Owner ~= World) or false then
					if not PlyEnts[Owner] then PlyEnts[Owner] = {} end

					table.insert(PlyEnts[Owner], ent)
				end
			end

			AAS.PlyReq = {}

			for Owner, EntList in pairs(PlyEnts) do
				local Cost = CostSystem.CalcCostsFromEnts(EntList)

				AAS.PlyReq[Owner] = (AAS.PlyReq[Owner] or 0) + Cost
			end

			for _, v in player.Iterator() do
				AAS.PlyReq[v] = math.ceil(AAS.PlyReq[v] or 0)
				v:SetNW2Int("UsedRequisition", AAS.PlyReq[v] or 0)
			end

			NextReqCheck = ST() + 5
		end
	end

	do	-- Hooks
		local QueuedPrimitives	= {}
		local QueuedDupes		= {}

		-- This hook is called in the Primitives mod whenever a Primitive is *finished* rebuilding physics
		-- Previously with AAS, before ACF had volumetric armor, this didn't matter, but now cost is affected by volume
		-- Upon spawn, a primitive is not its final shape/size and as such will have a vastly different cost than it should
		hook.Add("Primitive_PostRebuildPhysics", "DupePrimitiveQueue", function(ent)
			QueuedPrimitives[ent]	= nil
		end)

		local function RemoveDupe(DupeEnts)
			for _, ent in pairs(DupeEnts) do
				if IsValid(ent) then ent:Remove() end
			end
		end

		local function ChargeDupe(DupeID)
			if not QueuedDupes[DupeID] then return end
			local DupeInfo	= QueuedDupes[DupeID]
			local Dupe		= DupeInfo.Dupe
			local Ply		= DupeInfo.Ply

			local Pass = true
			for ent in pairs(DupeInfo.Primitives) do
				if QueuedPrimitives[ent] == true then Pass = false break end
			end

			if (not Pass) and (DupeInfo.Checks < 5) then
				DupeInfo.Checks = DupeInfo.Checks + 1
				timer.Simple(0.5, function() ChargeDupe(DupeID) end)

				return
			end

			local Cost, Breakdown = CostSystem.CalcCostsFromEnts(DupeInfo.DupeEnts)
			Cost = math.ceil(Cost)

			net.Start("AAS.CostPanel")
				net.WriteVector(Dupe.HitPos + Vector(0, 0, 32))
				net.WriteTable(Breakdown)
				net.WriteUInt(math.min(Cost, 4095), 12)
			net.Send(Ply)

			AAS.Funcs.CalcRequisition()

			if Cost > (AAS.Funcs.GetSetting("Max Requisition", 300) - Ply:GetNW2Int("UsedRequisition")) then
				AAS.Funcs.Msg({Colors.ErrorCol, "Not enough total requisition to spawn!"}, Ply)
				if not GetGlobalBool("EditMode", false) then RemoveDupe(DupeInfo.DupeEnts) end
			else
				local CheckList	= {}

				local NumEnts	= table.Count(DupeInfo.DupeEnts)

				for _ = 1 , math.ceil(NumEnts / 20) do
					local Ent = table.Random(DupeInfo.DupeEnts)
					table.insert(CheckList, Ent)
				end

				if GetGlobalBool("EditMode", false) == false then
					AAS.Funcs.Msg({
						Colors.BasicCol, "After 5 seconds this will cost you ",
						Color(255, 127, 127), tostring(Cost),
						Colors.BasicCol, " of your ",
						Colors.GoodCol, tostring(Ply:GetRequisition()),
						Colors.BasicCol, " requisition."},
					Ply)

					timer.Simple(5, function()
						for _, ent in ipairs(CheckList) do
							if not IsValid(ent) then return end
						end

						print("Charging " .. Ply:Nick() .. " for " .. Cost)

						local CanAfford = Ply:ChargeRequisition(Cost, "Cost of dupe")

						if not CanAfford then
							AAS.Funcs.Msg({Colors.ErrorCol, "You can't afford this dupe!"}, Ply)

							RemoveDupe(DupeInfo.DupeEnts)
						end
					end)
				end
			end

			QueuedDupes[DupeID] = nil
		end

		-- This captures when a player spawns a dupe with Advanced Duplicator 2
		-- This will check the cost of the vehicle and notify the player of that cost, and have a 5 second timer before that cost is deducted from the player
		-- The player can remove it within those 5 seconds so the cost isn't deducted
		-- There are two random entities picked from the dupe that get checked for existing before cost is applied
		hook.Add("AdvDupe_FinishPasting", "CheckDupe", function(Dupe) -- force the requisition calculator to run when a dupe is done pasting
			local DupeEnts = Dupe[1].CreatedEntities
			local Ply = Dupe[1].Player
			if not IsValid(Ply) then return end

			local DupeID	= Ply:SteamID64() .. "_" .. (math.random(100, 10000) * 256)
			local DelayCost	= false
			local DupeInfo	= {
				Dupe		= Dupe[1],
				Ply			= Ply,
				DupeEnts	= DupeEnts,
				Primitives	= {},
				Checks		= 0
			}

			for _, Ent in pairs(DupeEnts) do
				if Ent.IsPrimitive then
					DelayCost					= true
					DupeInfo.Primitives[Ent]	= true
					QueuedPrimitives[Ent]		= true
				end
			end

			QueuedDupes[DupeID]	= DupeInfo

			if not DelayCost then
				ChargeDupe(DupeID)
			else
				timer.Simple(0.5, function() ChargeDupe(DupeID) end)
			end
		end)
	end
end