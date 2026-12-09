# IOS0a — contract artefacts

**Concepts covered.** One contract shared by two clients: a JSON Schema for the payload envelope,
plain SQL DDL that both GRDB and Room can express, deterministic `UUIDv5` identity, and fixtures
that freeze display derivation and merge outcomes. The verifier (`shared/scripts/verify_contract.py`)
executes the parts that need no toolchain: JSON validity, the four identity vectors, the DDL on
SQLite, and every payload's `display` against data-contract §1.1. The key idea is that a fixture is
the contract, not sample data: both clients run the same bytes and cannot quietly diverge.

**Exercise.** Add a merge payload with a missing `display` member and run
`python3 shared/scripts/verify_contract.py`; fix it until the verifier passes, then add a second
payload whose `shortDesc` disagrees with §1.1 and observe the verifier reject it. That is the loop
IOS1/AND1 build on.
