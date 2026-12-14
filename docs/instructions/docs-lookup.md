# Finding the document a prompt refers to (tag: `docs-lookup`)

1. When a prompt says "the document" without a name, look in memory and the conversation context first.
2. Among candidates, prefer the one that appears most often and most recently.
3. If still unclear, create a new document for the task instead of searching `docs/`.
