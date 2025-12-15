use framework "AppKit"

-- This script's sole purpose is to retrieve and return the track information.
-- The external shell script (scrobble.sh) handles timestamping and logging.

on run
	-- Default status message if nothing is playing or if info is incomplete
	set output to "Status: No active media session detected. Nothing logged."
	
	-- We use a try block to handle potential runtime errors from accessing the private framework.
	try
		-- Load MediaRemote framework classes into the ObjC runtime
		set MediaRemote to current application's NSBundle's bundleWithPath:"/System/Library/PrivateFrameworks/MediaRemote.framework/"
		MediaRemote's load()
		
		set MRNowPlayingRequest to current application's NSClassFromString("MRNowPlayingRequest")
		
		-- Get the player path. 
		set playerPath to MRNowPlayingRequest's localNowPlayingPlayerPath()
		
		-- If playerPath is missing, it means no app is registered as a media player. Exit gracefully.
		if playerPath is missing value then
			return "Status: No active media session detected. Nothing logged."
		end if
		
		-- Get the client object from the player path.
		set playerClient to playerPath's client()
		
		-- If the client is missing, the app has likely been quit. Exit gracefully.
		if playerClient is missing value then
			return "Status: No active media session detected. Nothing logged."
		end if
		
		set rawAppName to (playerClient's displayName())
		if rawAppName is not equal to missing value then
			set appName to rawAppName as text
		else
			set appName to "Unknown App"
		end if
		
		-- Get the item info dictionary
		set infoDict to MRNowPlayingRequest's localNowPlayingItem()'s nowPlayingInfo()

		-- Check if there is actual info (i.e., something is playing)
		if (infoDict is not equal to missing value) then
			
			-- Initialize safe variables
			set title to ""
			set artist to ""
			set elapsedTime to 0
			set persistentID to "0"
			set playbackRate to 0 -- Default to paused
			
			-- 1. Attempt to retrieve standard Artist and Title fields (e.g., Apple Music)
			set rawStandardArtist to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoArtist"
			set rawStandardTitle to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoTitle"

			-- Check if the standard Artist field is available and not empty
			if rawStandardArtist is not equal to missing value and (rawStandardArtist as text) is not equal to "" then
				-- Use standard metadata
				set artist to my trim_whitespace(rawStandardArtist as text)
				
				if rawStandardTitle is not equal to missing value then
					set title to my trim_whitespace(rawStandardTitle as text)
				else
					set title to "Unknown Title"
				end if
				
			else
				-- 2. Standard artist field is missing, proceed to custom parsing for browser clients (e.g., Bandcamp in Waterfox)
				
				-- Retrieve the combined title field
				set rawCombinedTitle to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoTitle"
				
				if rawCombinedTitle is not equal to missing value then
					set combinedTitle to rawCombinedTitle as text
					
					-- 2a. Clean the string: Remove leading "play" emoji and trim whitespace
					if combinedTitle starts with "▶︎ " then
						set combinedTitle to text from character 3 to end of combinedTitle
					end if
					set combinedTitle to my trim_whitespace(combinedTitle)

					-- 2b. Split the cleaned string by the pipe separator (" | ")
					set {TID, AppleScript's text item delimiters} to {AppleScript's text item delimiters, " | "}
					set titleParts to text items of combinedTitle
					set AppleScript's text item delimiters to TID

					if (count of titleParts) is greater than 1 then
						-- First part is Title, second is Artist (based on previous debug)
						set title to my trim_whitespace(item 1 of titleParts)
						set artist to my trim_whitespace(item 2 of titleParts)
					else
						-- If no separator is found, use the whole string as the title
						set title to combinedTitle
						set artist to "Unknown Artist"
					end if
					
				end if
				
			end if
			
			-- Get the Persistent ID for more reliable track change detection
			set rawPersistentID to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoPersistentID"
			if rawPersistentID is not equal to missing value then
				set persistentID to rawPersistentID as text
			end if
			
			-- Get the playback rate (1 = playing, 0 = paused)
			set rawPlaybackRate to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoPlaybackRate"
			if rawPlaybackRate is not equal to missing value then
				set playbackRate to rawPlaybackRate's doubleValue()
			end if
			
			-- Get the elapsed time of the track
			set rawElapsedTime to infoDict's valueForKey:"kMRMediaRemoteNowPlayingInfoElapsedTime"
			if rawElapsedTime is not equal to missing value then
				-- Coercing 'as number' is fragile. It's more robust to get the value directly from the Obj-C object.
				-- This prevents "Can't make «class ocid» ... into type number" errors.
				set elapsedTime to rawElapsedTime's doubleValue()
			else
				set elapsedTime to 0
			end if
			
			-- Only log data if both Title and Artist are present AND the artist isn't the fallback
			if title is not equal to "" and artist is not equal to "" and artist is not equal to "Unknown Artist" then
				-- Finally, check if the track is actually playing
				if playbackRate > 0 then
					set trackString to (persistentID as text) & " | " & (elapsedTime as text) & " | " & appName & " | " & artist & " - " & title
					
					-- Set the output to the scrobble string
					set output to trackString
				else
					set output to "Status: Media is paused in " & appName & ". Nothing logged."
				end if
			else
				set output to "Status: Media playing in " & appName & ", but info is incomplete. Nothing logged."
			end if
		-- else branch (no active media session) is handled by the initial 'output' setting
		end if
	on error errMsg number errNum
		set output to "FATAL BRIDGE ERROR: " & errMsg & " (Code: " & errNum & "). Logging failed."
	end try
	
	-- Return the result for the shell script to capture.
	return output
end run

-- Helper function to trim leading and trailing whitespace from a string
on trim_whitespace(inputString)
	set text item delimiters to ""
	set trimmedString to inputString
	
	repeat while trimmedString starts with space
		set trimmedString to text from character 2 to end of trimmedString
	end repeat
	
	repeat while trimmedString ends with space
		set trimmedString to text from character 1 to (length of trimmedString) - 1
	end repeat
	
	return trimmedString
end trim_whitespace