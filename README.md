# StandardsGov

A governance smart contract for managing educational standards on the Stacks blockchain. Faculty members and administrators collaborate to propose, deliberate, and vote on policy changes. An external oracle verifies decisions before they are enacted on-chain, ensuring an additional layer of legitimacy for every outcome.

---

## Table of Contents

- [Description](#description)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation and Setup](#installation-and-setup)
- [Contract Functions](#contract-functions)
  - [Role Management](#role-management)
  - [Governance Proposals](#governance-proposals)
  - [Standards Enactment](#standards-enactment)
  - [Read-Only Queries](#read-only-queries)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Deployment Guide](#deployment-guide)
- [Error Reference](#error-reference)
- [Security Notes](#security-notes)

---

## Description

StandardsGov is a Clarity smart contract (version 1.0.0) deployed on the Stacks blockchain. It provides a fully on-chain governance framework for educational institutions that need a transparent, tamper-resistant process for creating, updating, and archiving educational standards.

The system is built around three principals:

- **Contract Owner** -- Deploys the contract, registers administrators, configures the oracle, and can transfer ownership.
- **Faculty and Administrators** -- Registered members who propose changes and cast weighted votes.
- **Oracle** -- An off-chain or semi-trusted entity whose address is registered on-chain. The oracle reviews passed proposals and provides a final approval or rejection before any standard is written to the registry.

All decisions are transparent and auditable: every vote, proposal, oracle note, and enacted standard is permanently recorded on the Stacks blockchain.

---

## Features

**Role-Based Access Control**
- Three-tier role system: contract owner, administrator, and faculty member.
- Administrators carry twice the voting weight of faculty members.
- The owner can register admins, promote faculty to admin, and remove members at any time.

**Structured Proposal System**
- Any registered faculty member or administrator can open a governance proposal.
- Four proposal types are supported: create a new standard, update an existing standard, archive an existing standard, and general policy change.
- Each proposal records the proposer, a title, a UTF-8 description, a target standard (where applicable), and full vote tallies.

**Weighted Voting**
- Faculty votes carry a weight of 1; administrator votes carry a weight of 2.
- A 50% quorum of total eligible weight must participate before a result can be escalated.
- A 60% supermajority of participating weight must be FOR a proposal for it to pass.
- All thresholds are calculated in basis points (10 000 = 100%) to avoid floating-point errors.

**Fixed Voting Window**
- Voting is open for exactly 1 008 blocks from the moment a proposal is created, which corresponds to approximately one week on the Stacks mainnet at the default block time of roughly ten minutes per block.

**Oracle Verification**
- After a vote closes and quorum is confirmed, any registered member may escalate the proposal to the oracle for independent review.
- The oracle inspects the result and either approves or rejects it, optionally attaching human-readable notes.
- Only oracle-approved proposals can be enacted.

**Standards Registry**
- Active standards are stored on-chain with a title, category, description, version number, creator, and a back-reference to the proposal that enacted them.
- Updates bump the version counter automatically.
- Archiving marks a standard as deprecated without deleting its history.

**Full Audit Trail**
- Every vote by every member on every proposal is retrievable individually.
- Compact summary views are available for quick dashboards.

---

## Technical Specifications

| Parameter | Value |
|---|---|
| Blockchain | Stacks |
| Language | Clarity |
| Contract version | 1.0.0 |
| Voting duration | 1 008 blocks (~1 week) |
| Quorum threshold | 50% of total eligible weight (5 000 basis points) |
| Approval threshold | 60% of participating weight (6 000 basis points) |
| Faculty vote weight | 1 |
| Administrator vote weight | 2 |
| Proposal types | 1 = New Standard, 2 = Update Standard, 3 = Archive Standard, 4 = Policy Change |
| Proposal statuses | 1 = Voting, 2 = Pending Oracle, 3 = Approved, 4 = Rejected, 5 = Enacted |
| Standard statuses | 1 = Active, 2 = Archived |
| Vote options | 1 = For, 2 = Against, 3 = Abstain |

### Data Storage

| Map / Variable | Purpose |
|---|---|
| `contract-owner` | Stores the deploying principal |
| `oracle-principal` | Optional principal for the registered oracle |
| `proposal-count` | Auto-incrementing proposal ID counter |
| `standard-count` | Auto-incrementing standard ID counter |
| `total-faculty` | Count of active faculty members |
| `total-admins` | Count of active administrators |
| `member-roles` | Maps each principal to its role code |
| `proposals` | Full proposal records indexed by ID |
| `votes` | Per-member vote records indexed by (proposal-id, voter) |
| `standards` | Educational standard records indexed by ID |

---

## Installation and Setup

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) 18+ (optional, for off-chain tooling)
- A [Leather](https://leather.io/) or [Xverse](https://www.xverse.app/) wallet for mainnet or testnet deployment

### Clone and Initialize

```bash
git clone <repository-url>
cd standards-gov
clarinet check
```

`clarinet check` performs static analysis and type-checking on the Clarity source. All checks must pass with no errors before deployment.

### Project Structure

```
standards-gov/
  contracts/
    standards-gov.clar       # Main governance contract
  tests/
    standards-gov_test.ts    # Clarinet test suite
  Clarinet.toml              # Project configuration
  README.md
```

### Running Tests

```bash
clarinet test
```

To run tests with verbose output and coverage information:

```bash
clarinet test --coverage
```

### Local Devnet

Start an isolated local Stacks node for development:

```bash
clarinet devnet start
```

This launches a local Stacks blockchain with pre-funded accounts. Interact with the contract through the Clarinet console:

```bash
clarinet console
```

Example console session:

```clarity
;; Register an administrator
(contract-call? .standards-gov register-admin 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; Register a faculty member
(contract-call? .standards-gov register-faculty 'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG)

;; Set the oracle
(contract-call? .standards-gov set-oracle 'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC)
```

---

## Contract Functions

### Role Management

---

#### `register-faculty`

```clarity
(define-public (register-faculty (member principal)) (response bool uint))
```

Registers a principal as a faculty member. Faculty members can create proposals and vote with a weight of 1.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `member` | `principal` | The Stacks address to register as faculty |

**Access**: Contract owner or any registered administrator.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-ALREADY-REGISTERED` (101)

---

#### `register-admin`

```clarity
(define-public (register-admin (member principal)) (response bool uint))
```

Registers a principal as an administrator. Administrators can create proposals, vote with a weight of 2, register faculty members, and enact approved proposals.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `member` | `principal` | The Stacks address to register as administrator |

**Access**: Contract owner only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-ALREADY-REGISTERED` (101)

---

#### `promote-to-admin`

```clarity
(define-public (promote-to-admin (member principal)) (response bool uint))
```

Promotes an existing faculty member to the administrator role. The member's contribution to `total-faculty` is decremented and `total-admins` is incremented, which immediately adjusts the total eligible voting weight for future proposals.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `member` | `principal` | The faculty member to promote |

**Access**: Contract owner only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-NOT-REGISTERED` (102)

---

#### `remove-member`

```clarity
(define-public (remove-member (member principal)) (response bool uint))
```

Removes a registered member from the system. Their role entry is deleted and the appropriate counter (`total-faculty` or `total-admins`) is decremented. Existing votes already cast by this member remain on-chain and are not retroactively altered.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `member` | `principal` | The member to remove |

**Access**: Contract owner or any registered administrator.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-NOT-REGISTERED` (102)

---

#### `set-oracle`

```clarity
(define-public (set-oracle (oracle principal)) (response bool uint))
```

Registers or replaces the oracle principal. The oracle is the only address permitted to call `oracle-verify-proposal`. Replacing the oracle does not affect proposals already in the `PENDING-ORACLE` state -- those must be resolved by the previous oracle or the owner must manage accordingly.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `oracle` | `principal` | The Stacks address of the oracle |

**Access**: Contract owner only.

**Errors**: `ERR-NOT-AUTHORIZED` (100)

---

#### `transfer-ownership`

```clarity
(define-public (transfer-ownership (new-owner principal)) (response bool uint))
```

Transfers the contract owner role to a new principal. The new owner immediately gains all owner-level privileges. The previous owner loses them. The new owner cannot be the same as the current owner.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `new-owner` | `principal` | The Stacks address of the incoming owner |

**Access**: Contract owner only.

**Errors**: `ERR-NOT-AUTHORIZED` (100)

---

### Governance Proposals

---

#### `create-proposal`

```clarity
(define-public (create-proposal
    (title              (string-ascii 100))
    (description        (string-utf8 500))
    (proposal-type      uint)
    (target-standard-id (optional uint))
  ) (response uint uint))
```

Opens a new governance proposal. Voting begins immediately at the current block height and closes after 1 008 blocks. The function returns the new proposal's ID.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `title` | `(string-ascii 100)` | Short human-readable title; must be non-empty |
| `description` | `(string-utf8 500)` | Full description of the proposed change |
| `proposal-type` | `uint` | 1 = New Standard, 2 = Update Standard, 3 = Archive Standard, 4 = Policy Change |
| `target-standard-id` | `(optional uint)` | Required for types 2 and 3; the ID of the standard being modified |

**Notes**
- Proposal types 2 (Update) and 3 (Archive) require a non-`none` `target-standard-id`.
- Proposal types 1 and 4 may pass `none` for `target-standard-id`.

**Access**: Any registered faculty member or administrator.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-INVALID-INPUT` (109), `ERR-STANDARD-NOT-FOUND` (108)

---

#### `vote-on-proposal`

```clarity
(define-public (vote-on-proposal (proposal-id uint) (vote uint)) (response bool uint))
```

Casts a weighted vote on an open proposal. Each member may vote only once per proposal. Votes are tallied immediately into the proposal record.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the target proposal |
| `vote` | `uint` | 1 = For, 2 = Against, 3 = Abstain |

**Vote Weight**: Faculty members contribute 1 unit; administrators contribute 2 units.

**Access**: Any registered faculty member or administrator.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-INVALID-STATUS` (104), `ERR-VOTING-CLOSED` (106), `ERR-ALREADY-VOTED` (105), `ERR-INVALID-INPUT` (109)

---

#### `submit-for-oracle-review`

```clarity
(define-public (submit-for-oracle-review (proposal-id uint)) (response bool uint))
```

Transitions a closed, quorum-passing proposal from `STATUS-VOTING` to `STATUS-PENDING-ORACLE`. This function can be called by any registered member once the voting window has ended. The oracle will then review the result.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to escalate |

**Pre-conditions**
- The proposal must be in `STATUS-VOTING`.
- The current block height must be past the proposal's `voting-end` block.
- An oracle address must be configured.
- At least one eligible voter must exist.
- The 50% quorum threshold must have been met.

**Access**: Any registered faculty member or administrator.

**Errors**: `ERR-ORACLE-NOT-SET` (111), `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-INVALID-STATUS` (104), `ERR-VOTING-OPEN` (107), `ERR-NO-ELIGIBLE-VOTERS` (112), `ERR-QUORUM-NOT-MET` (110)

---

#### `oracle-verify-proposal`

```clarity
(define-public (oracle-verify-proposal
    (proposal-id uint)
    (approved    bool)
    (notes       (optional (string-utf8 200)))
  ) (response bool uint))
```

Called exclusively by the registered oracle to render a final verdict on a proposal awaiting review. If `approved` is `true`, the proposal status becomes `STATUS-APPROVED` and any registered administrator may then enact it. If `false`, the status becomes `STATUS-REJECTED` and no further action is possible.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal under review |
| `approved` | `bool` | `true` to approve, `false` to reject |
| `notes` | `(optional (string-utf8 200))` | Optional human-readable explanation from the oracle |

**Access**: Registered oracle address only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-INVALID-STATUS` (104)

---

### Standards Enactment

All three enactment functions require the caller to be a registered administrator, the proposal to be in `STATUS-APPROVED`, the proposal to be oracle-verified, and the 60% approval threshold to have been met.

---

#### `enact-new-standard`

```clarity
(define-public (enact-new-standard
    (proposal-id uint)
    (title       (string-ascii 100))
    (category    (string-ascii 50))
    (description (string-utf8 500))
  ) (response uint uint))
```

Creates a new entry in the educational standards registry. The standard is initialised at version 1 with `STD-ACTIVE` status. Returns the new standard's ID. The proposal is marked `STATUS-ENACTED` upon success.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The approved proposal of type 1 authorizing this action |
| `title` | `(string-ascii 100)` | Title for the new standard; must be non-empty |
| `category` | `(string-ascii 50)` | Category or subject area |
| `description` | `(string-utf8 500)` | Full description of the standard |

**Access**: Registered administrator only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-INVALID-STATUS` (104), `ERR-WRONG-PROPOSAL-TYPE` (113), `ERR-QUORUM-NOT-MET` (110), `ERR-INVALID-INPUT` (109)

---

#### `enact-update-standard`

```clarity
(define-public (enact-update-standard
    (proposal-id     uint)
    (standard-id     uint)
    (new-description (string-utf8 500))
  ) (response bool uint))
```

Updates the description of an active standard and increments its version number. The contract verifies that the proposal's `target-standard-id` matches the supplied `standard-id`. The proposal is marked `STATUS-ENACTED` upon success.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The approved proposal of type 2 authorizing this action |
| `standard-id` | `uint` | The ID of the standard to update |
| `new-description` | `(string-utf8 500)` | Replacement description text |

**Access**: Registered administrator only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-STANDARD-NOT-FOUND` (108), `ERR-INVALID-STATUS` (104), `ERR-WRONG-PROPOSAL-TYPE` (113), `ERR-QUORUM-NOT-MET` (110)

---

#### `enact-archive-standard`

```clarity
(define-public (enact-archive-standard
    (proposal-id uint)
    (standard-id uint)
  ) (response bool uint))
```

Marks an active standard as `STD-ARCHIVED`. Archived standards remain in the registry for historical reference but cannot be updated by future proposals. The contract verifies that the proposal's `target-standard-id` matches the supplied `standard-id`. The proposal is marked `STATUS-ENACTED` upon success.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The approved proposal of type 3 authorizing this action |
| `standard-id` | `uint` | The ID of the standard to archive |

**Access**: Registered administrator only.

**Errors**: `ERR-NOT-AUTHORIZED` (100), `ERR-PROPOSAL-NOT-FOUND` (103), `ERR-STANDARD-NOT-FOUND` (108), `ERR-INVALID-STATUS` (104), `ERR-WRONG-PROPOSAL-TYPE` (113), `ERR-QUORUM-NOT-MET` (110)

---

### Read-Only Queries

These functions do not modify state and can be called without a transaction by any principal.

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-proposal` | `proposal-id: uint` | `(optional proposal)` | Full record for the specified proposal |
| `get-standard` | `standard-id: uint` | `(optional standard)` | Full record for the specified standard |
| `get-vote` | `proposal-id: uint`, `voter: principal` | `(optional vote)` | The vote cast by a specific address on a specific proposal |
| `get-member-role` | `member: principal` | `uint` | Returns 0 (none), 1 (faculty), or 2 (admin) |
| `is-member-faculty` | `member: principal` | `bool` | True if the address holds the faculty role |
| `is-member-admin` | `member: principal` | `bool` | True if the address holds the admin role |
| `get-proposal-count` | -- | `uint` | The ID of the most recently created proposal |
| `get-standard-count` | -- | `uint` | The ID of the most recently created standard |
| `get-membership-stats` | -- | `{faculty, admins, total-eligible-weight}` | Snapshot of current membership and total voting weight |
| `get-oracle` | -- | `(optional principal)` | The currently registered oracle address |
| `get-contract-owner` | -- | `principal` | The current contract owner |
| `check-proposal-thresholds` | `proposal-id: uint` | `{quorum-met, approval-met}` | Boolean flags for each threshold |
| `get-voting-summary` | `proposal-id: uint` | `(optional summary)` | Compact dashboard view of vote tallies and status |

---

## Proposal Lifecycle

The following diagram describes the complete state machine for a governance proposal.

```
   [Created]
       |
       v
  STATUS-VOTING (1)
  - Open for VOTING-DURATION blocks
  - Members cast weighted votes
       |
       | Voting window closes + quorum met
       | (submit-for-oracle-review called)
       v
  STATUS-PENDING-ORACLE (2)
  - Awaiting oracle verdict
       |
       +------------ oracle approves -----------> STATUS-APPROVED (3)
       |                                               |
       +------------ oracle rejects -----------> STATUS-REJECTED (4)
                                                       (terminal)

  STATUS-APPROVED (3)
  - Admin calls enact-new-standard,
    enact-update-standard, or
    enact-archive-standard
       |
       v
  STATUS-ENACTED (5)
  (terminal)
```

**Notes**
- A proposal that fails to meet quorum after the voting window cannot be escalated and remains in `STATUS-VOTING` permanently. It is effectively dead.
- A policy-change proposal (type 4) has no corresponding enactment function; the approved status itself serves as the on-chain record of the decision.

---

## Deployment Guide

### Testnet Deployment

1. Configure your deployer account in `Clarinet.toml` with a funded testnet private key.

2. Deploy to the Stacks testnet:

```bash
clarinet deployments apply --testnet
```

3. Verify the deployment by reading the contract owner:

```bash
stacks-cli call-read-only \
  --contract-address <deployer-address>.standards-gov \
  --function-name get-contract-owner \
  --testnet
```

### Mainnet Deployment

1. Ensure you have sufficient STX in your deployer wallet to cover contract deployment fees.

2. Audit the contract thoroughly (see Security Notes below) before proceeding.

3. Deploy to mainnet:

```bash
clarinet deployments apply --mainnet
```

4. Immediately after deployment, execute the following bootstrap sequence as the contract owner:

```clarity
;; 1. Register administrators
(contract-call? .standards-gov register-admin 'SP_ADMIN_ADDRESS_1)
(contract-call? .standards-gov register-admin 'SP_ADMIN_ADDRESS_2)

;; 2. Set the oracle
(contract-call? .standards-gov set-oracle 'SP_ORACLE_ADDRESS)

;; 3. Register initial faculty members (can be done by admins thereafter)
(contract-call? .standards-gov register-faculty 'SP_FACULTY_ADDRESS_1)
```

5. Optionally transfer ownership to a multi-sig or DAO controller address:

```clarity
(contract-call? .standards-gov transfer-ownership 'SP_NEW_OWNER_ADDRESS)
```

### Post-Deployment Checklist

- [ ] Oracle address is set and confirmed via `get-oracle`.
- [ ] At least one administrator is registered.
- [ ] At least two members total are registered so that quorum calculations are meaningful.
- [ ] Contract owner has been transferred to the appropriate governance key or multi-sig if the deployer is a hot wallet.
- [ ] A test proposal has been created and tracked through the full lifecycle on testnet before mainnet go-live.

---

## Error Reference

| Code | Constant | Description |
|---|---|---|
| u100 | `ERR-NOT-AUTHORIZED` | The caller does not have the required role or is attempting a self-referential operation |
| u101 | `ERR-ALREADY-REGISTERED` | The target principal already holds a role in the system |
| u102 | `ERR-NOT-REGISTERED` | The target principal is not registered (used when a specific role is expected) |
| u103 | `ERR-PROPOSAL-NOT-FOUND` | No proposal exists with the given ID |
| u104 | `ERR-INVALID-STATUS` | The proposal or standard is not in the expected status for this operation |
| u105 | `ERR-ALREADY-VOTED` | The caller has already cast a vote on this proposal |
| u106 | `ERR-VOTING-CLOSED` | The voting window for this proposal has ended |
| u107 | `ERR-VOTING-OPEN` | The voting window has not yet closed; oracle escalation is premature |
| u108 | `ERR-STANDARD-NOT-FOUND` | No standard exists with the given ID, or a required target ID was not supplied |
| u109 | `ERR-INVALID-INPUT` | A parameter value is out of the accepted range or is empty |
| u110 | `ERR-QUORUM-NOT-MET` | Fewer than 50% of total eligible weight participated, or approval threshold was not reached |
| u111 | `ERR-ORACLE-NOT-SET` | No oracle address has been configured |
| u112 | `ERR-NO-ELIGIBLE-VOTERS` | Total eligible voting weight is zero; no members are registered |
| u113 | `ERR-WRONG-PROPOSAL-TYPE` | The proposal type does not match the enactment function being called |

---

## Security Notes

### Oracle Trust Assumption

The oracle is a single point of trust in this system. A compromised or malicious oracle can reject legitimate proposals or approve illegitimate ones. Operators should consider:

- Running the oracle key in a hardware security module (HSM) or a multi-party computation (MPC) setup.
- Documenting a clear, public policy that governs how the oracle evaluates proposals so that rejections can be challenged off-chain.
- Rotating the oracle periodically using `set-oracle`.

### No Vote Delegation

Votes are bound to `tx-sender` and cannot be delegated. Members must cast their own votes. This prevents vote proxying but also means inactive members reduce effective participation and may impede quorum.

### Immutable Vote History

Once a vote is recorded in the `votes` map it cannot be changed or retracted. Members should deliberate carefully before calling `vote-on-proposal`.

### Removed Members and Past Votes

When `remove-member` is called, the member's past votes are not removed from tallies. This is by design to preserve the integrity of historical vote counts. However, their weight is no longer reflected in `total-eligible-weight`, which affects quorum calculations for future proposals.

### Self-Registration Prevention

The contract prevents the contract owner from registering itself as a faculty member or administrator (`asserts! (not (is-eq member tx-sender))`), and prevents self-ownership transfer. This closes a naive privilege escalation path.

### Proposal Finality

There is no mechanism to cancel a proposal once created. A proposal with zero votes or failed quorum simply becomes inert after the voting window closes. Plan your governance calendar to ensure sufficient member participation before opening proposals.

### Integer Arithmetic

All thresholds are computed in basis points using integer multiplication before division to avoid truncation errors. Specifically, the comparisons `(>= (* participated u10000) (* eligible QUORUM-BPS))` and `(>= (* for-weight u10000) (* participated APPROVAL-BPS))` are used rather than dividing first. This is the correct approach in Clarity and eliminates rounding vulnerabilities.

### Ownership Key Security

The contract owner address controls oracle configuration, administrator registration, and ownership transfer. This key should be stored in cold storage or a multi-signature wallet. Compromise of the owner key is equivalent to compromise of the entire governance system.

### Audit Recommendation

Before deploying to mainnet with real institutional data, commission a formal security audit from a Clarity-specialist firm. Pay particular attention to the quorum and approval logic, the oracle integration surface, and edge cases around member removal during active proposals.

---

## License

This project is provided as open-source software. See the LICENSE file in the repository root for terms.

---

## Contributing

Contributions and issue reports are welcome. Please open a pull request with a clear description of the change and any relevant test cases added to the Clarinet test suite.
