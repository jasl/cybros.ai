# Files, images and memory

## Files and attachments

Attach files with repeatable `rho run --attach PATH` options or by sending a file in Telegram. The daemon must be able to read CLI attachment paths. Documents keep a Nexus upload reference; the model can import them into the selected runner, inspect them with its tools and publish an output file.

The browser shows linked artifacts, offers inline **Preview** for Markdown (`.md`, `.markdown`) and supported image formats, and downloads any artifact through rho, including artifacts on a separate runner. **Browser file upload is not currently available**: use CLI attachments, Telegram, or files already present on the runner.

When rho creates a file for you, it publishes the result with `file_publish`. The reply shows the published file as a downloadable attachment; a remote filesystem path alone is not a download link. A parent reply also includes files from the exact Subagent results it accepted, so the parent need not publish those files again. Telegram sends these files with the parent report unless the worker has its own selected result destination.

Installing rho on a host does not install every document parser or project dependency. The published Docker image includes language toolchains, Chromium, document conversion tools, fonts and Python file-work libraries, described to the model by its installed `workspace-tools` skill.

## Review working directory changes

Each reply with recorded file changes has an **Edited files** card beneath it. Replies without recorded changes show no card. The card belongs to that reply: committing Git, editing files later, reopening the page or changing the Conversation's Runner does not replace its recorded diff.

1. Expand the card to see the changed files and added/deleted line counts. **Show more files** expands a longer list.
2. Choose a changed file, then a removed or added line. Write a comment and choose **Add feedback to message**.
3. Review the ordinary message draft and send it. Feedback includes the original path, side, line, code excerpt, baseline and reply identity. It does not change files or approve tool effects.

The Runner compares its bound working root before the Run's first write with the recorded state after its returned write tools. Existing dirty files form part of that starting state; the comparison does not require a Git commit. Snapshots can include concurrent human or other process edits in the same directory, so they do not prove exclusive authorship. Background processes that continue writing after a tool returns and interrupted tools may leave changes outside the recorded snapshot.

Checkpoint exclusions and capture limits apply. Each recorded review retains at most 200 files and 48 KiB of JSON, with each text patch limited to 32 KiB. Binary, oversized and omitted patches are labeled; an incomplete file list is marked. The patches remain in the execution results after local checkpoints expire and can be viewed without contacting the Runner. Pruned execution details, disabled checkpoints and older replies without recorded diffs have no historical card.

Adding a comment copies it into the Conversation's ordinary message draft. Review comments retain their original excerpts without rechecking today's files. Add feedback to the message before navigating away; unsent drafts do not survive closing the page. An uncertain send can be retried with its original key within 24 hours. After that window the page stops retrying and asks you to check history before composing a new message.

## Images

Image input depends on the selected model's capabilities; keeping an attachment does not imply that a model can view its media type. To generate or edit images, set the image model under **Plugins → Images** to an available image-generation model.

rho captures that choice in each execution's declaration. Nexus generates the
images and keeps the results as downloadable attachments, so an accepted image
call can finish while rho is offline. Reference images must already be uploaded;
the Runner's file tools import local files before the image call. rho displays
the retained result when it reconnects.

## Memory

Ask rho to remember a preference, a confirmed fact or a project decision, or to forget an existing note. The assistant uses Nexus's memory tools during ordinary work and searches relevant memory when a request needs it. Memory is stored as logical documents bound to the conversation's context — conversation notes, shared workspace knowledge, the answering agent's own notes, and its notes about the current person under `speaker/` — separate from working files and from the full conversation history.

Every Bot remembers a person separately. Your private Bot uses the same `speaker/` memory for you that an external Bot uses for each visitor. External Bots can update conversation and Speaker notes, read shared workspace knowledge, and cannot read Agent-private or Human-owned memory.

Open the conversation title menu and choose **Memory bindings** to select the
collections used by future turns. **Automatic defaults** selects applicable
scope defaults, **Memory off** selects none, and **Custom bindings** replaces
the complete list. Give each binding a unique path root and choose read-only
or read/write access. The source picker loads your authorized collection inventory;
select a named collection to pin its UUID instead of following a scope default.
Use **Load more collections** for later pages. Nexus still checks source authority
and the Agent's memory limits when saving and using the selection.

The dialog shows the currently resolved bindings and collection states. Speaker
defaults stay relative to each person unless you supply an explicit Speaker UUID.
Bot and ingress conversations are read-only here, as are archived conversations.
A failed save keeps the draft for correction and does not retry automatically.
Saving affects future work; accepted executions retain their captured collection
identities. Removing a binding or turning memory off does not delete its documents.

Inspect the documents from the terminal:

```sh
rho memory CONVERSATION_ID ls
rho memory CONVERSATION_ID read conversation/project.md
rho memory CONVERSATION_ID grep deployment
```

Use a path returned by `ls`. The same command supports `write`, `edit` and `delete`.
Paths refer to collections selected by the conversation; names such as `group/`
are aliases and do not themselves establish who can read the notes. The commands
pin collection and document identity plus version before writing, and report
conflicts for you to reconsider. The daemon uses a known conversation's original workspace; if an older conversation is not found after switching workspaces, select its original workspace and retry.

All actions accept `--speaker SPEAKER_UUID` to select an unbound `speaker/` root, with existing bindings and root permissions still enforced. Without it, a conversation answered by the Main Agent uses the owner's Speaker; other conversations require an explicit selector for unbound Speaker notes.

A model saying it remembered something should be backed by a successful memory operation. Memory guidance does not guarantee that every model records or recalls every relevant fact.

## Background memory review

Optional memory review updates one chosen document with stable notes and a dated index of past work after completed replies. Enable it from the conversation's title menu or the terminal:

```sh
rho memory-review CONVERSATION_ID enable --path speaker/review.md
rho memory-review CONVERSATION_ID status --json
rho memory-review CONVERSATION_ID disable
```

Choose a writable root already bound to that conversation; a shared conversation can use `conversation/review.md`. For the Main Agent, `speaker/review.md` selects your own notes. For a Bot's unbound Speaker root, pass `--speaker SPEAKER_UUID` to select a person explicitly. Enabling starts with future replies and does not extract existing history. Review uses the completed reply's model unless `--model PROVIDER/MODEL` is given and can incur model charges. **Plugins → Memory review** also offers **Review every conversation** as the default for conversations that have not chosen; a Speaker destination then selects the first completed reply's captured Speaker.

A Speaker review remains attached to that selected person's document. Replies from another Speaker do not update it, and review does not bind the conversation's other participants to that person. Enable review again with an explicit Speaker to choose another document, or choose conversation memory for shared notes.

Review keeps the source conversation's access rules. A failed review leaves its answer and previous memory intact. A newer edit, changed binding, changed answerer or changed subject makes a stale
review skip its write. Review pins the selected collection and document UUIDs;
replacing a collection or recreating the path cannot redirect its proposal.
Collection Archive prevents writes; Delete does not silently allocate another
default. Deleting the selected document stops automatic writes until you
explicitly enable review again; deleting a note does not delete the original conversation.

Background memory review runs in rho and requires the daemon to be online.
