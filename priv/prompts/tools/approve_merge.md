Approve the merge of an Irreversible Card on the Owner's grant. The Owner grants it with one line in your chat:
"merge <repo>#<n>", such as "merge conductor#546". Conductor then updates the Card's branch in its turn of the merge
queue, runs CI once, and merges the pull request. Each grant approves its Card once. With no grant, Conductor refuses
the call and names the line for the Owner to write.
