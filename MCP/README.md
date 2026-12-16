# Input Index for Codex

Ask Codex to **show six videos from #ClothingMotion** or **find the blue shots in #SnowMotion-Board**. Give it a public Are.na channel URL to browse image candidates. When you ask it to save a selection, keep Input Index open so the app can process the files.

## What the tools do

| Tool | Result |
| --- | --- |
| `search_library` | Matches all words against filenames, tags, notes, sources, collections, subject labels and colors. Supports image, video, favorites and pagination. |
| `preview_reference` | Returns a JPEG thumbnail for a matching library ID. |
| `check_sources` | Checks up to 100 links against current records, merged sources and the import queue. |
| `list_arena_images` | Lists public images on one page of an Are.na channel, with dimensions, preview links and saved status. |
| `save_references` | Queues up to 10 individual public Are.na image blocks or X posts with an MP4. Each post contributes its first video. |

Use `check_sources` after an import. Only `saved` confirms a library record. Identical links, tracking parameters and repeat X post IDs are deduplicated. The desktop app also checks file contents. If an import stalls, check the app's error log. The server remembers a new request for 45 seconds while the app processes it. If a service limits requests, wait for the indicated delay and retry only missing links.

An optional collection name adds a searchable fragment to the source link, such as `#SnowMotion-Board`. Search `#SnowMotion` for all matching groups. Existing records, manual tags and folders stay unchanged.

## Setup on another Mac

Open the desktop app once. Run these commands from the MCP directory with uv, Python 3.12 and the Codex CLI installed.

```sh
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python -r requirements.txt
.venv/bin/python -m unittest -v
codex mcp add input-index --env "INPUT_INDEX_LIBRARY=Input Index" -- "$PWD/.venv/bin/python" -I "$PWD/server.py"
codex mcp get input-index
```

For a library stored under `~/Pictures/Clippings`, use `INPUT_INDEX_LIBRARY=Clippings` instead. The app's display name may still be Input Index. Open a new chat to load the tools. Use `codex mcp remove input-index` to disconnect the server without changing any media.

## Privacy

The server runs locally over stdio. It reads the selected library and returns requested metadata or thumbnails to the MCP client. Search and preview need no external API. Public Are.na metadata comes from api.are.na. Public X post paths are sent to api.fxtwitter.com to locate video on video.twimg.com. No browser session or account keys are used.

Only the desktop app writes the library index, fetches the selected media and applies its configured storage and sync settings. The server writes queue packets to the app's Inbox3 and has no delete tool.
