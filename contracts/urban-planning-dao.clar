;; PlanDAO - Decentralized Urban Planning DAO
;; A governance system for democratic urban planning decisions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-voting-closed (err u104))
(define-constant err-voting-not-ended (err u105))
(define-constant err-insufficient-balance (err u106))
(define-constant err-invalid-proposal (err u107))
(define-constant err-proposal-executed (err u108))
(define-constant err-proposal-not-approved (err u109))
(define-constant err-contract-paused (err u110))
(define-constant err-invalid-parameters (err u111))
(define-constant err-quorum-not-met (err u112))
(define-constant err-delegation-failed (err u113))

;; Data Variables
(define-data-var proposal-counter uint u0)
(define-data-var contract-paused bool false)
(define-data-var minimum-proposal-deposit uint u1000000)
(define-data-var voting-period uint u1440) ;; blocks (~10 days)
(define-data-var quorum-percentage uint u20) ;; 20% quorum required
(define-data-var approval-threshold uint u60) ;; 60% approval needed
(define-data-var total-voting-power uint u0)

;; Data Maps
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    budget-required: uint,
    start-block: uint,
    end-block: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: (string-ascii 20),
    executed: bool,
    category: (string-ascii 50),
    implementation-timeline: uint
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote-weight: uint,
    support: bool,
    vote-block: uint
  }
)

(define-map member-voting-power
  { member: principal }
  { voting-power: uint, delegated-to: (optional principal) }
)

(define-map delegated-power
  { delegate: principal }
  { total-delegated: uint }
)

(define-map proposal-comments
  { proposal-id: uint, comment-id: uint }
  {
    commenter: principal,
    comment: (string-utf8 300),
    timestamp: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (check-contract-active)
  (not (var-get contract-paused))
)

(define-private (calculate-vote-weight (voter principal))
  (let
    (
      (member-data (map-get? member-voting-power { member: voter }))
      (base-power (default-to u0 (get voting-power member-data)))
      (is-delegated (get delegated-to member-data))
    )
    (if (is-some is-delegated)
      u0
      base-power
    )
  )
)

(define-private (is-voting-active (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) false))
      (current-block stacks-block-height)
    )
    (and
      (>= current-block (get start-block proposal))
      (<= current-block (get end-block proposal))
      (is-eq (get status proposal) "active")
    )
  )
)

(define-private (calculate-quorum (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) false))
      (total-votes (get total-votes proposal))
      (total-power (var-get total-voting-power))
      (quorum-required (* total-power (var-get quorum-percentage)))
    )
    (if (> total-power u0)
      (>= (* total-votes u100) quorum-required)
      false
    )
  )
)

(define-private (has-approval (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) false))
      (votes-for (get votes-for proposal))
      (total-votes (get total-votes proposal))
      (threshold (var-get approval-threshold))
    )
    (if (> total-votes u0)
      (>= (* votes-for u100) (* total-votes threshold))
      false
    )
  )
)

;; Public Functions

;; Initialize member voting power
(define-public (register-member (voting-power uint))
  (begin
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (> voting-power u0) err-invalid-parameters)
    (map-set member-voting-power
      { member: tx-sender }
      { voting-power: voting-power, delegated-to: none }
    )
    (var-set total-voting-power (+ (var-get total-voting-power) voting-power))
    (ok true)
  )
)

;; Submit new urban planning proposal
(define-public (submit-proposal
  (title (string-ascii 100))
  (description (string-utf8 500))
  (budget-required uint)
  (category (string-ascii 50))
  (implementation-timeline uint)
)
  (let
    (
      (proposal-id (+ (var-get proposal-counter) u1))
      (member-data (unwrap! (map-get? member-voting-power { member: tx-sender }) err-unauthorized))
      (start-block (+ stacks-block-height u10))
      (end-block (+ start-block (var-get voting-period)))
    )
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (>= (get voting-power member-data) (var-get minimum-proposal-deposit)) err-insufficient-balance)
    (asserts! (> (len title) u0) err-invalid-parameters)
    (asserts! (> (len description) u0) err-invalid-parameters)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: tx-sender,
        title: title,
        description: description,
        budget-required: budget-required,
        start-block: start-block,
        end-block: end-block,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        status: "active",
        executed: false,
        category: category,
        implementation-timeline: implementation-timeline
      }
    )
    
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (support bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
      (vote-weight (calculate-vote-weight tx-sender))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (is-voting-active proposal-id) err-voting-closed)
    (asserts! (> vote-weight u0) err-unauthorized)
    
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote-weight: vote-weight,
        support: support,
        vote-block: stacks-block-height
      }
    )
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        votes-for: (if support (+ (get votes-for proposal) vote-weight) (get votes-for proposal)),
        votes-against: (if support (get votes-against proposal) (+ (get votes-against proposal) vote-weight)),
        total-votes: (+ (get total-votes proposal) vote-weight)
      })
    )
    
    (ok true)
  )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (> current-block (get end-block proposal)) err-voting-not-ended)
    (asserts! (is-eq (get status proposal) "active") err-invalid-proposal)
    
    (let
      (
        (quorum-met (calculate-quorum proposal-id))
        (approved (has-approval proposal-id))
        (new-status (if (and quorum-met approved) "approved" "rejected"))
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { status: new-status })
      )
      (ok new-status)
    )
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
    )
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (or (is-contract-owner) (is-eq tx-sender (get proposer proposal))) err-unauthorized)
    (asserts! (is-eq (get status proposal) "approved") err-proposal-not-approved)
    (asserts! (not (get executed proposal)) err-proposal-executed)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )
    
    (ok true)
  )
)

;; Delegate voting power to another member
(define-public (delegate-voting-power (delegate principal))
  (let
    (
      (member-data (unwrap! (map-get? member-voting-power { member: tx-sender }) err-unauthorized))
      (current-delegation (get delegated-to member-data))
      (vote-power (get voting-power member-data))
      (delegate-data (default-to { total-delegated: u0 } (map-get? delegated-power { delegate: delegate })))
    )
    (asserts! (check-contract-active) err-contract-paused)
    (asserts! (not (is-eq tx-sender delegate)) err-invalid-parameters)
    (asserts! (is-none current-delegation) err-delegation-failed)
    
    (map-set member-voting-power
      { member: tx-sender }
      { voting-power: vote-power, delegated-to: (some delegate) }
    )
    
    (map-set delegated-power
      { delegate: delegate }
      { total-delegated: (+ (get total-delegated delegate-data) vote-power) }
    )
    
    (ok true)
  )
)

;; Revoke delegation
(define-public (revoke-delegation)
  (let
    (
      (member-data (unwrap! (map-get? member-voting-power { member: tx-sender }) err-unauthorized))
      (current-delegate (unwrap! (get delegated-to member-data) err-delegation-failed))
      (vote-power (get voting-power member-data))
      (delegate-data (unwrap! (map-get? delegated-power { delegate: current-delegate }) err-not-found))
    )
    (asserts! (check-contract-active) err-contract-paused)
    
    (map-set member-voting-power
      { member: tx-sender }
      { voting-power: vote-power, delegated-to: none }
    )
    
    (map-set delegated-power
      { delegate: current-delegate }
      { total-delegated: (- (get total-delegated delegate-data) vote-power) }
    )
    
    (ok true)
  )
)

;; Update governance parameters (owner only)
(define-public (update-voting-period (new-period uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-parameters)
    (var-set voting-period new-period)
    (ok true)
  )
)

(define-public (update-quorum (new-quorum uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (and (> new-quorum u0) (<= new-quorum u100)) err-invalid-parameters)
    (var-set quorum-percentage new-quorum)
    (ok true)
  )
)

(define-public (update-approval-threshold (new-threshold uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (and (> new-threshold u50) (<= new-threshold u100)) err-invalid-parameters)
    (var-set approval-threshold new-threshold)
    (ok true)
  )
)

(define-public (update-minimum-deposit (new-deposit uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> new-deposit u0) err-invalid-parameters)
    (var-set minimum-proposal-deposit new-deposit)
    (ok true)
  )
)

;; Pause/unpause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member-info (member principal))
  (map-get? member-voting-power { member: member })
)

(define-read-only (get-delegated-power (delegate principal))
  (map-get? delegated-power { delegate: delegate })
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-counter))
)

(define-read-only (get-voting-period)
  (ok (var-get voting-period))
)

(define-read-only (get-quorum-percentage)
  (ok (var-get quorum-percentage))
)

(define-read-only (get-approval-threshold)
  (ok (var-get approval-threshold))
)

(define-read-only (get-minimum-deposit)
  (ok (var-get minimum-proposal-deposit))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-total-voting-power)
  (ok (var-get total-voting-power))
)

(define-read-only (check-proposal-status (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
    )
    (ok {
      status: (get status proposal),
      votes-for: (get votes-for proposal),
      votes-against: (get votes-against proposal),
      total-votes: (get total-votes proposal),
      executed: (get executed proposal)
    })
  )
)

(define-read-only (can-vote (proposal-id uint) (voter principal))
  (let
    (
      (vote-weight (calculate-vote-weight voter))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: voter }))
      (is-active (is-voting-active proposal-id))
    )
    (ok (and (> vote-weight u0) (is-none existing-vote) is-active))
  )
)

;; title: urban-planning-dao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

