#!/bin/bash

# ==============================================================================
# Scrobbler Wrapper Script: Handles execution, timestamping, and file logging.
# ==============================================================================

# Configuration
# NOTE: This path assumes get_now_playing.scpt is in the same directory.
APPLESCRIPT_PATH="./get_now_playing.scpt"

# Default log file location, can be overridden by flags.
LOG_FILE="scrobbler.log"
# Path for the "now playing" file for OBS, enabled by a flag.
NOW_PLAYING_FILE=""

# --- Help Function ---
show_help() {
    cat << EOF
Usage: $(basename "$0") [options]

Continuously polls for currently playing media and logs it.

Options:
  -l, --log-file <path>          Specify the path for the scrobble log file.
                                 (Default: ${LOG_FILE})
  -n, --now-playing-file <path>  Enable 'Now Playing' mode for OBS.
                                 Outputs the current track to a single-line file.
  -h, --help                     Display this help message and exit.
EOF
}

# --- Argument Parsing ---
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -l|--log-file)
            LOG_FILE="$2"
            shift # past argument
            shift # past value
            ;;
        -n|--now-playing-file)
            NOW_PLAYING_FILE="$2"
            shift # past argument
            shift # past value
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            show_help >&2
            exit 1
            ;;
    esac
done

# Variable to store the last successfully logged track info to prevent duplicates.
LAST_TRACK_ID=""
# Variable to store the last known elapsed time for the currently playing track.
LAST_ELAPSED_TIME=-1


echo "Scrobbler started. Polling every 5 seconds. Press Ctrl+C to stop."

while true; do
    # 1. Execute the AppleScript and capture its standard output.
    # '2>/dev/null' suppresses osascript's framework error messages.
    TRACK_INFO=$(osascript "${APPLESCRIPT_PATH}" 2>/dev/null)

    # Check for any kind of status or error message from the AppleScript.
    # A valid track string will not start with "Status:" or "FATAL".
    if [[ "$TRACK_INFO" != "Status:"* && "$TRACK_INFO" != "FATAL"* ]]; then
        
        # Parse the output from AppleScript: "PersistentID | ElapsedTime | AppName | Artist - Title"
        CURRENT_PERSISTENT_ID=$(echo "$TRACK_INFO" | cut -d'|' -f1 | tr -d ' ')
        CURRENT_ELAPSED_TIME=$(echo "$TRACK_INFO" | cut -d'|' -f2 | tr -d ' ')
        CURRENT_TRACK_ID=$(echo "$TRACK_INFO" | cut -d'|' -f3- | sed 's/^ *//')

        # bc is needed for floating point comparison
        # We check for a new track ID OR if the same track has restarted (elapsed time is less than last check)
        # The elapsed time check also handles the initial state where LAST_ELAPSED_TIME is -1
        IS_NEW_PLAY=false

        # Determine the unique identifier for this play. Use PersistentID if it's not "0", otherwise fall back to the track string.
        CURRENT_UNIQUE_ID="${CURRENT_PERSISTENT_ID}"
        if [[ "${CURRENT_UNIQUE_ID}" == "0" ]]; then
            CURRENT_UNIQUE_ID="${CURRENT_TRACK_ID}"
        fi

        if [[ -n "$CURRENT_TRACK_ID" && "$CURRENT_UNIQUE_ID" != "$LAST_TRACK_ID" ]]; then
            IS_NEW_PLAY=true

        # To detect a repeat play, check if the elapsed time has dropped below a small threshold (e.g., 3 seconds).
        # This prevents logging a new play when a user simply seeks backward in the same song.
        # The expression for bc is: (current < last) AND (current < 3)
        elif (( $(echo "($CURRENT_ELAPSED_TIME < $LAST_ELAPSED_TIME) && ($CURRENT_ELAPSED_TIME < 3)" | bc -l) )); then
            IS_NEW_PLAY=true
        fi

        if [[ "$IS_NEW_PLAY" = true ]]; then
            # Get the current timestamp
            TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
            UNIX_TIMESTAMP=$(date '+%s')

            # Construct the log entry using the track ID part of the string
            LOG_ENTRY="${TIMESTAMP} | ${UNIX_TIMESTAMP} | ${CURRENT_TRACK_ID}"

            # If "now playing" mode is enabled, write the artist and title to the specified file.
            if [[ -n "$NOW_PLAYING_FILE" ]]; then
                # Extract just the "Artist - Title" part
                ARTIST_TITLE=$(echo "$CURRENT_TRACK_ID" | cut -d'|' -f2- | sed 's/^ *//')
                echo "${ARTIST_TITLE}" > "${NOW_PLAYING_FILE}"
            fi

            # Append the entry to the log file.
            touch "${LOG_FILE}"
            echo "${LOG_ENTRY}" >> "${LOG_FILE}"
            
            echo "Logged: ${LOG_ENTRY}"
            
            # Update the last track ID
            LAST_TRACK_ID="${CURRENT_UNIQUE_ID}"
        fi

        # Always update the last known elapsed time for the current track
        LAST_ELAPSED_TIME=${CURRENT_ELAPSED_TIME}

    else
        # A status message was returned. Reset the state.
        LAST_TRACK_ID=""
        LAST_ELAPSED_TIME=-1

        # If "now playing" mode is enabled, clear the file since nothing is playing.
        if [[ -n "$NOW_PLAYING_FILE" ]]; then
            # Overwrite the file with an empty string.
            : > "${NOW_PLAYING_FILE}"
        fi

        # Only print messages that are not informational status updates.
        # This will show FATAL errors but keep the output clean otherwise.
        if [[ "$TRACK_INFO" != "Status:"* ]]; then
            echo "${TRACK_INFO}" >&2
        fi
    fi

    # Wait for 5 seconds before the next poll.
    sleep 5
done
