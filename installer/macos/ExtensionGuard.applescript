-- Run as a normal user. macOS handles profile installation and removal.
-- The app never changes SIP, installs a watchdog, or stores admin credentials.
on run
	set appPath to POSIX path of (path to me)
	set resourceDir to appPath & "Contents/Resources/"
	set guardPath to resourceDir & "guard-mac"
	set configPath to resourceDir & "extension-ids.json"
	set profilePath to (POSIX path of (path to temporary items)) & "ExtensionGuard.mobileconfig"
	repeat
		set choice to display dialog "Extension Guard — Browser protection" & return & return & "ON: generate and approve the extension policy in System Settings." & return & "OFF: remove the Extension Guard profile in System Settings." & return & "Status: verify effective policy in the browser." buttons {"Status", "Protection OFF", "Protection ON"} default button "Protection ON" with title "Extension Guard" with icon note
		set selectedButton to button returned of choice
		try
			if selectedButton is "Protection ON" then
				do shell script quoted form of guardPath & " on " & quoted form of configPath & " " & quoted form of profilePath
				display dialog "Approve the Extension Guard profile in Device Management (Profiles on older macOS). Protection is not active until the browser accepts the policy." buttons {"OK"} default button "OK"
			else if selectedButton is "Protection OFF" then
				do shell script quoted form of guardPath & " off"
				display dialog "Remove only the Extension Guard (local) profile. Restart your browser and verify policy removal." buttons {"OK"} default button "OK"
			else
				set browserChoice to choose from list {"Chrome", "Edge", "Brave", "Firefox"} with prompt "Choose a browser to verify effective enterprise policies."
				if browserChoice is not false then
					set browserName to item 1 of browserChoice
					if browserName is "Chrome" then
						do shell script "/usr/bin/open -a 'Google Chrome' 'chrome://policy'"
					else if browserName is "Edge" then
						do shell script "/usr/bin/open -a 'Microsoft Edge' 'edge://policy'"
					else if browserName is "Brave" then
						do shell script "/usr/bin/open -a 'Brave Browser' 'brave://policy'"
					else
						do shell script "/usr/bin/open -a Firefox"
						display dialog "Open about:policies in Firefox. Confirm ExtensionSettings lists the desired add-on as force_installed." buttons {"OK"} default button "OK"
					end if
				end if
			end if
		on error errorText number errorNumber
			if errorNumber is not -128 then display alert "Extension Guard" message errorText
		end try
	end repeat
end run
