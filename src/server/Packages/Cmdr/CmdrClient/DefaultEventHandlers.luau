const TextChatService = game:GetService("TextChatService")

return function(CmdrClient)
	CmdrClient:HandleEvent("Message", function(text: string)
		const channels = TextChatService:FindFirstChild("TextChannels")
		const channel = channels and channels:FindFirstChild("RBXSystem")

		if channel then
			channel:DisplaySystemMessage(`<font color="rgb(249, 217, 56)">[Announcement] {text}</font>`)
		else
			CmdrClient._interface.Window:AddLine(`[Announcement] {text}`)
		end
	end)

	CmdrClient:HandleEvent("AddLine", function(...: any)
		CmdrClient._interface.Window:AddLine(...)
	end)

	CmdrClient:HandleEvent("RunBeforeCommandRegisterHooks", function()
		CmdrClient.Dispatcher:RunBeforeCommandRegisterHooks()
	end)
end
