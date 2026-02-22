;; title: StandardsGov
;; version: 1.0.0
;; summary: Educational standards governance with faculty-administration participation and oracle-verified policy decisions
;; description:
;;   A governance contract for managing educational standards on the Stacks blockchain.
;;   Faculty and administrators collaborate to propose and vote on policy changes.
;;   An external oracle verifies and certifies decisions before they are enacted.
;;   Proposal types: (1) create standard, (2) update standard, (3) archive standard, (4) policy change.

;; ============================================================
;; CONSTANTS
;; ============================================================

;; --- Roles ---
(define-constant ROLE-NONE    u0)
(define-constant ROLE-FACULTY u1)
(define-constant ROLE-ADMIN   u2)

;; --- Proposal statuses ---
(define-constant STATUS-VOTING         u1)
(define-constant STATUS-PENDING-ORACLE u2)
(define-constant STATUS-APPROVED       u3)
(define-constant STATUS-REJECTED       u4)
(define-constant STATUS-ENACTED        u5)

;; --- Standard statuses ---
(define-constant STD-ACTIVE   u1)
(define-constant STD-ARCHIVED u2)

;; --- Vote options ---
(define-constant VOTE-FOR     u1)
(define-constant VOTE-AGAINST u2)
(define-constant VOTE-ABSTAIN u3)

;; --- Vote weights ---
(define-constant WEIGHT-FACULTY u1)
(define-constant WEIGHT-ADMIN   u2)

;; --- Governance thresholds (basis points: 10000 = 100%) ---
(define-constant QUORUM-BPS   u5000)  ;; 50% of total eligible weight must participate
(define-constant APPROVAL-BPS u6000)  ;; 60% of participating weight must be FOR

;; Voting window: ~1 week at ~10 min/block on Stacks
(define-constant VOTING-DURATION u1008)

;; --- Error codes ---
(define-constant ERR-NOT-AUTHORIZED     (err u100))
(define-constant ERR-ALREADY-REGISTERED (err u101))
(define-constant ERR-NOT-REGISTERED     (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u103))
(define-constant ERR-INVALID-STATUS     (err u104))
(define-constant ERR-ALREADY-VOTED      (err u105))
(define-constant ERR-VOTING-CLOSED      (err u106))
(define-constant ERR-VOTING-OPEN        (err u107))
(define-constant ERR-STANDARD-NOT-FOUND (err u108))
(define-constant ERR-INVALID-INPUT      (err u109))
(define-constant ERR-QUORUM-NOT-MET     (err u110))
(define-constant ERR-ORACLE-NOT-SET     (err u111))
(define-constant ERR-NO-ELIGIBLE-VOTERS (err u112))
(define-constant ERR-WRONG-PROPOSAL-TYPE (err u113))

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var contract-owner   principal tx-sender)
(define-data-var oracle-principal (optional principal) none)
(define-data-var proposal-count   uint u0)
(define-data-var standard-count   uint u0)
(define-data-var total-faculty    uint u0)
(define-data-var total-admins     uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Member role registry
(define-map member-roles principal uint)

;; Governance proposals
(define-map proposals
  uint
  {
    proposer:           principal,
    title:              (string-ascii 100),
    description:        (string-utf8 500),
    proposal-type:      uint,              ;; 1=new-standard 2=update-standard 3=archive-standard 4=policy-change
    target-standard-id: (optional uint),
    status:             uint,
    votes-for:          uint,              ;; weighted for votes
    votes-against:      uint,              ;; weighted against votes
    votes-abstain:      uint,              ;; weighted abstain votes
    total-weight:       uint,              ;; total weight of all votes cast
    voting-start:       uint,
    voting-end:         uint,
    oracle-verified:    bool,
    oracle-notes:       (optional (string-utf8 200)),
    created-at:         uint
  }
)

;; Individual votes: (proposal-id, voter) -> vote detail
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: uint, weight: uint }
)

;; Educational standards registry
(define-map standards
  uint
  {
    title:               (string-ascii 100),
    category:            (string-ascii 50),
    description:         (string-utf8 500),
    version:             uint,
    status:              uint,
    created-by:          principal,
    last-updated-by:     principal,
    enacted-by-proposal: uint,
    created-at:          uint,
    updated-at:          uint
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

(define-private (get-role (member principal))
  (default-to ROLE-NONE (map-get? member-roles member))
)

(define-private (is-faculty (member principal))
  (is-eq (get-role member) ROLE-FACULTY)
)

(define-private (is-admin (member principal))
  (is-eq (get-role member) ROLE-ADMIN)
)

(define-private (is-oracle (caller principal))
  (match (var-get oracle-principal)
    oracle-addr (is-eq caller oracle-addr)
    false
  )
)

(define-private (is-faculty-or-admin (member principal))
  (or (is-faculty member) (is-admin member))
)

;; Admin weight = 2, faculty weight = 1
(define-private (vote-weight-of (member principal))
  (if (is-admin member) WEIGHT-ADMIN WEIGHT-FACULTY)
)

;; Total eligible voting weight across all registered members
(define-private (total-eligible-weight)
  (+ (var-get total-faculty)
     (* (var-get total-admins) WEIGHT-ADMIN))
)

;; True when participated weight meets quorum threshold
(define-private (quorum-met (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p (let (
        (eligible (total-eligible-weight))
        (participated (get total-weight p))
      )
        (and
          (> eligible u0)
          (>= (* participated u10000) (* eligible QUORUM-BPS))
        )
      )
    false
  )
)

;; True when FOR weight meets approval threshold of participating weight
(define-private (approval-met (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p (let (
        (participated (get total-weight p))
        (for-weight   (get votes-for p))
      )
        (and
          (> participated u0)
          (>= (* for-weight u10000) (* participated APPROVAL-BPS))
        )
      )
    false
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - Role Management
;; ============================================================

;; Register a faculty member (callable by admin or contract owner)
(define-public (register-faculty (member principal))
  (begin
    (asserts! (or (is-contract-owner) (is-admin tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq member tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get-role member) ROLE-NONE) ERR-ALREADY-REGISTERED)
    (map-set member-roles member ROLE-FACULTY)
    (var-set total-faculty (+ (var-get total-faculty) u1))
    (ok true)
  )
)

;; Register an administrator (callable by contract owner only)
(define-public (register-admin (member principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq member tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get-role member) ROLE-NONE) ERR-ALREADY-REGISTERED)
    (map-set member-roles member ROLE-ADMIN)
    (var-set total-admins (+ (var-get total-admins) u1))
    (ok true)
  )
)

;; Promote an existing faculty member to administrator (owner only)
(define-public (promote-to-admin (member principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-faculty member) ERR-NOT-REGISTERED)
    (map-set member-roles member ROLE-ADMIN)
    (var-set total-faculty (- (var-get total-faculty) u1))
    (var-set total-admins (+ (var-get total-admins) u1))
    (ok true)
  )
)

;; Remove a member from the registry (owner or admin)
(define-public (remove-member (member principal))
  (let ((role (get-role member)))
    (asserts! (or (is-contract-owner) (is-admin tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq role ROLE-NONE)) ERR-NOT-REGISTERED)
    (if (is-eq role ROLE-FACULTY)
      (var-set total-faculty (- (var-get total-faculty) u1))
      (var-set total-admins (- (var-get total-admins) u1))
    )
    (map-delete member-roles member)
    (ok true)
  )
)

;; Set or replace the oracle principal (owner only)
(define-public (set-oracle (oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set oracle-principal (some oracle))
    (ok true)
  )
)

;; Transfer contract ownership (owner only)
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-NOT-AUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - Governance Proposals
;; ============================================================

;; Create a governance proposal; voting opens immediately and runs for VOTING-DURATION blocks.
;; proposal-type: 1=new-standard 2=update-standard 3=archive-standard 4=policy-change
;; target-standard-id is required for types 2 and 3.
(define-public (create-proposal
    (title              (string-ascii 100))
    (description        (string-utf8 500))
    (proposal-type      uint)
    (target-standard-id (optional uint))
  )
  (let (
    (new-id (+ (var-get proposal-count) u1))
  )
    (asserts! (is-faculty-or-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (asserts! (and (>= proposal-type u1) (<= proposal-type u4)) ERR-INVALID-INPUT)
    ;; Types 2 (update) and 3 (archive) require a target standard id
    (asserts!
      (or
        (is-eq proposal-type u1)
        (is-eq proposal-type u4)
        (is-some target-standard-id)
      )
      ERR-STANDARD-NOT-FOUND
    )
    (map-set proposals new-id {
      proposer:           tx-sender,
      title:              title,
      description:        description,
      proposal-type:      proposal-type,
      target-standard-id: target-standard-id,
      status:             STATUS-VOTING,
      votes-for:          u0,
      votes-against:      u0,
      votes-abstain:      u0,
      total-weight:       u0,
      voting-start:       stacks-block-height,
      voting-end:         (+ stacks-block-height VOTING-DURATION),
      oracle-verified:    false,
      oracle-notes:       none,
      created-at:         stacks-block-height
    })
    (var-set proposal-count new-id)
    (ok new-id)
  )
)

;; Cast a vote on an open proposal.
;; vote: 1=FOR  2=AGAINST  3=ABSTAIN
(define-public (vote-on-proposal (proposal-id uint) (vote uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (weight   (vote-weight-of tx-sender))
  )
    (asserts! (is-faculty-or-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-VOTING) ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height (get voting-end proposal)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    (asserts! (and (>= vote u1) (<= vote u3)) ERR-INVALID-INPUT)
    ;; Record the vote
    (map-set votes { proposal-id: proposal-id, voter: tx-sender } { vote: vote, weight: weight })
    ;; Accumulate into proposal tallies
    (map-set proposals proposal-id
      (merge proposal {
        votes-for:    (if (is-eq vote VOTE-FOR)
                        (+ (get votes-for proposal) weight)
                        (get votes-for proposal)),
        votes-against: (if (is-eq vote VOTE-AGAINST)
                         (+ (get votes-against proposal) weight)
                         (get votes-against proposal)),
        votes-abstain: (if (is-eq vote VOTE-ABSTAIN)
                         (+ (get votes-abstain proposal) weight)
                         (get votes-abstain proposal)),
        total-weight: (+ (get total-weight proposal) weight)
      })
    )
    (ok true)
  )
)

;; After voting ends and quorum is reached, submit the proposal to the oracle for review.
;; Any faculty or admin member may trigger this.
(define-public (submit-for-oracle-review (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-some (var-get oracle-principal)) ERR-ORACLE-NOT-SET)
    (asserts! (is-faculty-or-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-VOTING) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get voting-end proposal)) ERR-VOTING-OPEN)
    (asserts! (> (total-eligible-weight) u0) ERR-NO-ELIGIBLE-VOTERS)
    (asserts! (quorum-met proposal-id) ERR-QUORUM-NOT-MET)
    (map-set proposals proposal-id
      (merge proposal { status: STATUS-PENDING-ORACLE })
    )
    (ok true)
  )
)

;; Oracle finalises the proposal: approved or rejected, with optional notes.
(define-public (oracle-verify-proposal
    (proposal-id uint)
    (approved    bool)
    (notes       (optional (string-utf8 200)))
  )
  (let (
    (proposal     (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (final-status (if approved STATUS-APPROVED STATUS-REJECTED))
  )
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-PENDING-ORACLE) ERR-INVALID-STATUS)
    (map-set proposals proposal-id
      (merge proposal {
        status:          final-status,
        oracle-verified: true,
        oracle-notes:    notes
      })
    )
    (ok true)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - Standards Enactment
;; ============================================================

;; Enact an approved proposal of type 1 by creating a new educational standard.
(define-public (enact-new-standard
    (proposal-id uint)
    (title       (string-ascii 100))
    (category    (string-ascii 50))
    (description (string-utf8 500))
  )
  (let (
    (proposal   (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (new-std-id (+ (var-get standard-count) u1))
  )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-APPROVED) ERR-INVALID-STATUS)
    (asserts! (is-eq (get proposal-type proposal) u1) ERR-WRONG-PROPOSAL-TYPE)
    (asserts! (get oracle-verified proposal) ERR-NOT-AUTHORIZED)
    (asserts! (approval-met proposal-id) ERR-QUORUM-NOT-MET)
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (map-set standards new-std-id {
      title:               title,
      category:            category,
      description:         description,
      version:             u1,
      status:              STD-ACTIVE,
      created-by:          tx-sender,
      last-updated-by:     tx-sender,
      enacted-by-proposal: proposal-id,
      created-at:          stacks-block-height,
      updated-at:          stacks-block-height
    })
    (var-set standard-count new-std-id)
    (map-set proposals proposal-id (merge proposal { status: STATUS-ENACTED }))
    (ok new-std-id)
  )
)

;; Enact an approved proposal of type 2 by updating an existing standard's description and bumping its version.
(define-public (enact-update-standard
    (proposal-id     uint)
    (standard-id     uint)
    (new-description (string-utf8 500))
  )
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (standard (unwrap! (map-get? standards standard-id) ERR-STANDARD-NOT-FOUND))
  )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-APPROVED) ERR-INVALID-STATUS)
    (asserts! (is-eq (get proposal-type proposal) u2) ERR-WRONG-PROPOSAL-TYPE)
    (asserts! (get oracle-verified proposal) ERR-NOT-AUTHORIZED)
    (asserts! (approval-met proposal-id) ERR-QUORUM-NOT-MET)
    (asserts! (is-eq (get status standard) STD-ACTIVE) ERR-INVALID-STATUS)
    ;; Verify the proposal targeted this standard
    (asserts!
      (is-eq (get target-standard-id proposal) (some standard-id))
      ERR-STANDARD-NOT-FOUND
    )
    (map-set standards standard-id
      (merge standard {
        description:     new-description,
        version:         (+ (get version standard) u1),
        last-updated-by: tx-sender,
        updated-at:      stacks-block-height
      })
    )
    (map-set proposals proposal-id (merge proposal { status: STATUS-ENACTED }))
    (ok true)
  )
)

;; Enact an approved proposal of type 3 by archiving (deprecating) an active standard.
(define-public (enact-archive-standard
    (proposal-id uint)
    (standard-id uint)
  )
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (standard (unwrap! (map-get? standards standard-id) ERR-STANDARD-NOT-FOUND))
  )
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-APPROVED) ERR-INVALID-STATUS)
    (asserts! (is-eq (get proposal-type proposal) u3) ERR-WRONG-PROPOSAL-TYPE)
    (asserts! (get oracle-verified proposal) ERR-NOT-AUTHORIZED)
    (asserts! (approval-met proposal-id) ERR-QUORUM-NOT-MET)
    (asserts! (is-eq (get status standard) STD-ACTIVE) ERR-INVALID-STATUS)
    (asserts!
      (is-eq (get target-standard-id proposal) (some standard-id))
      ERR-STANDARD-NOT-FOUND
    )
    (map-set standards standard-id
      (merge standard {
        status:          STD-ARCHIVED,
        last-updated-by: tx-sender,
        updated-at:      stacks-block-height
      })
    )
    (map-set proposals proposal-id (merge proposal { status: STATUS-ENACTED }))
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Retrieve a full proposal record
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Retrieve a full standard record
(define-read-only (get-standard (standard-id uint))
  (map-get? standards standard-id)
)

;; Retrieve the vote cast by a specific voter on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get the numeric role for a member
(define-read-only (get-member-role (member principal))
  (get-role member)
)

;; Check whether an address is registered as faculty
(define-read-only (is-member-faculty (member principal))
  (is-faculty member)
)

;; Check whether an address is registered as admin
(define-read-only (is-member-admin (member principal))
  (is-admin member)
)

;; Current proposal counter (= id of latest proposal)
(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

;; Current standard counter (= id of latest standard)
(define-read-only (get-standard-count)
  (var-get standard-count)
)

;; Overview of registered voters and total eligible weight
(define-read-only (get-membership-stats)
  {
    faculty:               (var-get total-faculty),
    admins:                (var-get total-admins),
    total-eligible-weight: (total-eligible-weight)
  }
)

;; Current oracle address
(define-read-only (get-oracle)
  (var-get oracle-principal)
)

;; Current contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Quorum and approval status for a given proposal
(define-read-only (check-proposal-thresholds (proposal-id uint))
  {
    quorum-met:   (quorum-met proposal-id),
    approval-met: (approval-met proposal-id)
  }
)

;; Compact voting summary for a proposal
(define-read-only (get-voting-summary (proposal-id uint))
  (match (map-get? proposals proposal-id)
    p (some {
        proposal-id:           proposal-id,
        status:                (get status p),
        votes-for:             (get votes-for p),
        votes-against:         (get votes-against p),
        votes-abstain:         (get votes-abstain p),
        total-weight-cast:     (get total-weight p),
        total-eligible-weight: (total-eligible-weight),
        voting-end:            (get voting-end p),
        oracle-verified:       (get oracle-verified p),
        oracle-notes:          (get oracle-notes p)
      })
    none
  )
)
