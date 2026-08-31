# Repository Change Approval

Before modifying this repository, obtain the user's explicit approval.

This requirement applies to:

- Creating, editing, formatting, renaming, moving, or deleting files.
- Running commands or tools that generate or rewrite files.
- Installing, updating, or removing dependencies.
- Changing branches.

Read-only inspection, analysis, and reporting are allowed without approval.

Approval applies only to the specific change or group of changes described to the user. Do not treat approval for one change as continuing permission for unrelated or future changes.

## Git Actions

Staging changes, creating commits, and pushing to a remote are pre-approved and do not require explicit approval. Notify the user after each action, including a concise description of what was staged, committed, or pushed. This exception does not authorize unrelated repository modifications or branch changes.

## Mandatory Approval Checkpoint

Feature requests, problem descriptions, design discussions, questions, and proposed changes are not authorization to modify the project.

After discussing the work, the agent must:

1. Summarize the exact changes it proposes.
2. Stop and wait for explicit authorization.

Authorization is granted only when the user clearly responds with approval such as:

- “Go ahead.”
- “Do it.”
- “Make it so.”
- “Proceed with those changes.”

Phrases such as these are not approval:

- “Can we…?”
- “Is it possible…?”
- “I think we should…”
- “Let’s discuss…”
- “We need to…”
- Descriptions of desired behavior or additional requirements

Approval applies only to the exact summarized change set. New requirements discovered afterward require another approval checkpoint.

Do not modify files, build or restart containers, commit or push changes, deploy code, or alter production configuration while discussion is still underway.


## Conversation Document Archive

The user approved maintaining a local archive of files uploaded during this project's conversation.

- Copy each uploaded file into `Conversation Document Archive/Files/` without altering the original.
- Add or update its row in `Conversation Document Archive/archive-log.csv` with the archived filename, original filename and path, a useful description, original modification time, archive time, file size, and SHA-256 hash.
- This archival action is pre-approved only for conversation uploads. It does not authorize any other repository change.
- Keep the archive excluded from Git because uploaded materials may contain private business or identity information.
