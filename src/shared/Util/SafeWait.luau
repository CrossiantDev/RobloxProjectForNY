--!strict

local SafeWait = {}

local DEFAULT_TIMEOUT = 10

function SafeWait.WaitForChildWarn(
	parent: Instance,
	childName: string,
	timeoutSeconds: number?
): Instance?
	local timeout = if timeoutSeconds ~= nil then timeoutSeconds else DEFAULT_TIMEOUT
	local child = parent:FindFirstChild(childName)
	if child ~= nil then
		return child
	end

	child = parent:WaitForChild(childName, timeout)
	if child == nil then
		warn(
			string.format(
				"[SafeWait] Не найден объект '%s' внутри %s за %.1f сек.",
				childName,
				parent:GetFullName(),
				timeout
			)
		)
	end
	return child
end

function SafeWait.WaitForPath(
	root: Instance,
	pathSegments: { string },
	timeoutSeconds: number?
): Instance?
	local current: Instance? = root
	for _, segment in ipairs(pathSegments) do
		if current == nil then
			return nil
		end
		current = SafeWait.WaitForChildWarn(current, segment, timeoutSeconds)
	end
	return current
end

return SafeWait
