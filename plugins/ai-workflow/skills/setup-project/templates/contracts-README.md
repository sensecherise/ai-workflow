# Contracts

One file per contract between the repos in this workspace (an API, a shared schema), named `<name>.md`.
Each file has a `## Recent changes` section, newest entry on top: date, endpoint or table, request/response or DDL, and `Breaking change: yes/no — reason`.
The producer adds the entry in the same change as the code. A consumer reads `## Recent changes` before touching code that depends on the contract.
