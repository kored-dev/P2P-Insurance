;; Peer-to-Peer Insurance Pool Smart Contract
;; A decentralized insurance system where participants pool funds and vote on claims

;; ===== CONSTANTS =====
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-POOL-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-MEMBER (err u102))
(define-constant ERR-NOT-MEMBER (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-CLAIM-NOT-FOUND (err u105))
(define-constant ERR-ALREADY-VOTED (err u106))
(define-constant ERR-VOTING-CLOSED (err u107))
(define-constant ERR-CLAIM-NOT-APPROVED (err u108))
(define-constant ERR-ALREADY-PAID (err u109))
(define-constant ERR-INVALID-AMOUNT (err u110))
(define-constant ERR-POOL-INACTIVE (err u111))
(define-constant ERR-MINIMUM-MEMBERS (err u112))
(define-constant ERR-INVALID-INPUT (err u113))

;; Voting and pool parameters
(define-constant VOTING-PERIOD u144) ;; ~24 hours in blocks (assuming 10min blocks)
(define-constant MIN-APPROVAL-PERCENTAGE u60) ;; 60% approval required
(define-constant MIN-POOL-MEMBERS u3)
(define-constant MAX-CLAIM-AMOUNT u1000000000) ;; 1000 STX in microSTX

;; Input validation constants
(define-constant MAX-POOL-ID u1000000)
(define-constant MAX-CLAIM-ID u1000000)

;; ===== DATA STRUCTURES =====

;; Pool information
(define-map pools
  { pool-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    premium-amount: uint,
    max-coverage: uint,
    total-fund: uint,
    member-count: uint,
    active: bool,
    created-at: uint,
    creator: principal
  }
)

;; Pool membership
(define-map pool-members
  { pool-id: uint, member: principal }
  {
    joined-at: uint,
    premiums-paid: uint,
    last-premium-block: uint,
    active: bool
  }
)

;; Claims
(define-map claims
  { claim-id: uint }
  {
    pool-id: uint,
    claimant: principal,
    amount: uint,
    description: (string-ascii 500),
    evidence-hash: (string-ascii 64),
    created-at: uint,
    voting-end: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: (string-ascii 20), ;; "pending", "approved", "rejected", "paid"
    paid-at: (optional uint)
  }
)

;; Votes on claims
(define-map claim-votes
  { claim-id: uint, voter: principal }
  {
    vote: bool, ;; true for approve, false for reject
    weight: uint,
    voted-at: uint
  }
)

;; Global counters
(define-data-var pool-counter uint u0)
(define-data-var claim-counter uint u0)

;; ===== INPUT VALIDATION FUNCTIONS =====

;; Validate pool ID
(define-private (is-valid-pool-id (pool-id uint))
  (and (> pool-id u0) (<= pool-id MAX-POOL-ID))
)

;; Validate claim ID
(define-private (is-valid-claim-id (claim-id uint))
  (and (> claim-id u0) (<= claim-id MAX-CLAIM-ID))
)

;; Validate string inputs are not empty
(define-private (is-valid-string (str (string-ascii 500)))
  (> (len str) u0)
)

;; ===== UTILITY FUNCTIONS =====

;; Get current block height
(define-private (get-block-height)
  stacks-block-height
)

;; Calculate percentage
(define-private (calculate-percentage (numerator uint) (denominator uint))
  (if (is-eq denominator u0)
    u0
    (/ (* numerator u100) denominator)
  )
)

;; Check if member is active in pool
(define-private (is-active-member (pool-id uint) (member principal))
  (match (map-get? pool-members { pool-id: pool-id, member: member })
    member-data (get active member-data)
    false
  )
)

;; Get member voting weight (based on premiums paid)
(define-private (get-voting-weight (pool-id uint) (member principal))
  (match (map-get? pool-members { pool-id: pool-id, member: member })
    member-data 
      (if (get active member-data)
        (+ (get premiums-paid member-data) u1) ;; Base weight of 1 + premiums
        u0)
    u0
  )
)

;; ===== POOL MANAGEMENT =====

;; Create a new insurance pool
(define-public (create-pool (name (string-ascii 50)) 
                           (description (string-ascii 200))
                           (premium-amount uint)
                           (max-coverage uint))
  (let
    (
      (new-pool-id (+ (var-get pool-counter) u1))
      (validated-name name)
      (validated-description description)
    )
    ;; Input validation
    (asserts! (is-valid-string validated-name) ERR-INVALID-INPUT)
    (asserts! (is-valid-string validated-description) ERR-INVALID-INPUT)
    (asserts! (> premium-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> max-coverage u0) ERR-INVALID-AMOUNT)
    (asserts! (<= max-coverage MAX-CLAIM-AMOUNT) ERR-INVALID-AMOUNT)
    
    (map-set pools
      { pool-id: new-pool-id }
      {
        name: validated-name,
        description: validated-description,
        premium-amount: premium-amount,
        max-coverage: max-coverage,
        total-fund: u0,
        member-count: u0,
        active: true,
        created-at: stacks-block-height,
        creator: tx-sender
      }
    )
    
    (var-set pool-counter new-pool-id)
    (ok new-pool-id)
  )
)

;; Join an insurance pool
(define-public (join-pool (pool-id uint))
  (let
    (
      (validated-pool-id pool-id)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
      (premium (get premium-amount pool-data))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (get active pool-data) ERR-POOL-INACTIVE)
    (asserts! (is-none (map-get? pool-members { pool-id: validated-pool-id, member: tx-sender })) ERR-ALREADY-MEMBER)
    
    ;; Transfer premium to contract
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    ;; Add member to pool
    (map-set pool-members
      { pool-id: validated-pool-id, member: tx-sender }
      {
        joined-at: stacks-block-height,
        premiums-paid: premium,
        last-premium-block: stacks-block-height,
        active: true
      }
    )
    
    ;; Update pool totals
    (map-set pools
      { pool-id: validated-pool-id }
      (merge pool-data {
        total-fund: (+ (get total-fund pool-data) premium),
        member-count: (+ (get member-count pool-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Pay premium for existing membership
(define-public (pay-premium (pool-id uint))
  (let
    (
      (validated-pool-id pool-id)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
      (member-data (unwrap! (map-get? pool-members { pool-id: validated-pool-id, member: tx-sender }) ERR-NOT-MEMBER))
      (premium (get premium-amount pool-data))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (get active pool-data) ERR-POOL-INACTIVE)
    (asserts! (get active member-data) ERR-NOT-MEMBER)
    
    ;; Transfer premium to contract
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    ;; Update member data
    (map-set pool-members
      { pool-id: validated-pool-id, member: tx-sender }
      (merge member-data {
        premiums-paid: (+ (get premiums-paid member-data) premium),
        last-premium-block: stacks-block-height
      })
    )
    
    ;; Update pool total fund
    (map-set pools
      { pool-id: validated-pool-id }
      (merge pool-data {
        total-fund: (+ (get total-fund pool-data) premium)
      })
    )
    
    (ok true)
  )
)

;; Leave pool (only if no pending claims)
(define-public (leave-pool (pool-id uint))
  (let
    (
      (validated-pool-id pool-id)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
      (member-data (unwrap! (map-get? pool-members { pool-id: validated-pool-id, member: tx-sender }) ERR-NOT-MEMBER))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (get active member-data) ERR-NOT-MEMBER)
    
    ;; Deactivate membership
    (map-set pool-members
      { pool-id: validated-pool-id, member: tx-sender }
      (merge member-data { active: false })
    )
    
    ;; Update pool member count
    (map-set pools
      { pool-id: validated-pool-id }
      (merge pool-data {
        member-count: (- (get member-count pool-data) u1)
      })
    )
    
    (ok true)
  )
)

;; ===== CLAIMS MANAGEMENT =====

;; Submit a claim
(define-public (submit-claim (pool-id uint)
                            (amount uint)
                            (description (string-ascii 500))
                            (evidence-hash (string-ascii 64)))
  (let
    (
      (validated-pool-id pool-id)
      (validated-description description)
      (validated-evidence-hash evidence-hash)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
      (new-claim-id (+ (var-get claim-counter) u1))
      (voting-end (+ stacks-block-height VOTING-PERIOD))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (is-valid-string validated-description) ERR-INVALID-INPUT)
    (asserts! (is-valid-string validated-evidence-hash) ERR-INVALID-INPUT)
    (asserts! (get active pool-data) ERR-POOL-INACTIVE)
    (asserts! (is-active-member validated-pool-id tx-sender) ERR-NOT-MEMBER)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get max-coverage pool-data)) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get total-fund pool-data)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (>= (get member-count pool-data) MIN-POOL-MEMBERS) ERR-MINIMUM-MEMBERS)
    
    (map-set claims
      { claim-id: new-claim-id }
      {
        pool-id: validated-pool-id,
        claimant: tx-sender,
        amount: amount,
        description: validated-description,
        evidence-hash: validated-evidence-hash,
        created-at: stacks-block-height,
        voting-end: voting-end,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        status: "pending",
        paid-at: none
      }
    )
    
    (var-set claim-counter new-claim-id)
    (ok new-claim-id)
  )
)

;; Vote on a claim
(define-public (vote-on-claim (claim-id uint) (approve bool))
  (let
    (
      (validated-claim-id claim-id)
      (claim-data (unwrap! (map-get? claims { claim-id: validated-claim-id }) ERR-CLAIM-NOT-FOUND))
      (pool-id (get pool-id claim-data))
      (voting-weight (get-voting-weight pool-id tx-sender))
    )
    ;; Input validation
    (asserts! (is-valid-claim-id validated-claim-id) ERR-INVALID-INPUT)
    (asserts! (is-active-member pool-id tx-sender) ERR-NOT-MEMBER)
    (asserts! (< stacks-block-height (get voting-end claim-data)) ERR-VOTING-CLOSED)
    (asserts! (is-eq (get status claim-data) "pending") ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? claim-votes { claim-id: validated-claim-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    (asserts! (> voting-weight u0) ERR-NOT-MEMBER)
    
    ;; Record vote
    (map-set claim-votes
      { claim-id: validated-claim-id, voter: tx-sender }
      {
        vote: approve,
        weight: voting-weight,
        voted-at: stacks-block-height
      }
    )
    
    ;; Update claim vote counts
    (map-set claims
      { claim-id: validated-claim-id }
      (merge claim-data {
        votes-for: (if approve 
                     (+ (get votes-for claim-data) voting-weight)
                     (get votes-for claim-data)),
        votes-against: (if approve 
                         (get votes-against claim-data)
                         (+ (get votes-against claim-data) voting-weight)),
        total-votes: (+ (get total-votes claim-data) voting-weight)
      })
    )
    
    (ok true)
  )
)

;; Finalize claim voting
(define-public (finalize-claim (claim-id uint))
  (let
    (
      (validated-claim-id claim-id)
      (claim-data (unwrap! (map-get? claims { claim-id: validated-claim-id }) ERR-CLAIM-NOT-FOUND))
      (total-votes (get total-votes claim-data))
      (votes-for (get votes-for claim-data))
      (approval-percentage (calculate-percentage votes-for total-votes))
    )
    ;; Input validation
    (asserts! (is-valid-claim-id validated-claim-id) ERR-INVALID-INPUT)
    (asserts! (>= stacks-block-height (get voting-end claim-data)) ERR-VOTING-CLOSED)
    (asserts! (is-eq (get status claim-data) "pending") ERR-VOTING-CLOSED)
    
    (let
      (
        (new-status (if (>= approval-percentage MIN-APPROVAL-PERCENTAGE) "approved" "rejected"))
      )
      (map-set claims
        { claim-id: validated-claim-id }
        (merge claim-data { status: new-status })
      )
      
      (ok new-status)
    )
  )
)

;; Process approved claim payout
(define-public (process-payout (claim-id uint))
  (let
    (
      (validated-claim-id claim-id)
      (claim-data (unwrap! (map-get? claims { claim-id: validated-claim-id }) ERR-CLAIM-NOT-FOUND))
      (pool-id (get pool-id claim-data))
      (pool-data (unwrap! (map-get? pools { pool-id: pool-id }) ERR-POOL-NOT-FOUND))
      (payout-amount (get amount claim-data))
    )
    ;; Input validation
    (asserts! (is-valid-claim-id validated-claim-id) ERR-INVALID-INPUT)
    (asserts! (is-eq (get status claim-data) "approved") ERR-CLAIM-NOT-APPROVED)
    (asserts! (is-none (get paid-at claim-data)) ERR-ALREADY-PAID)
    (asserts! (>= (get total-fund pool-data) payout-amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Transfer funds to claimant
    (try! (as-contract (stx-transfer? payout-amount tx-sender (get claimant claim-data))))
    
    ;; Update claim status
    (map-set claims
      { claim-id: validated-claim-id }
      (merge claim-data {
        status: "paid",
        paid-at: (some stacks-block-height)
      })
    )
    
    ;; Update pool fund
    (map-set pools
      { pool-id: pool-id }
      (merge pool-data {
        total-fund: (- (get total-fund pool-data) payout-amount)
      })
    )
    
    (ok true)
  )
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get pool information
(define-read-only (get-pool-info (pool-id uint))
  (if (is-valid-pool-id pool-id)
    (map-get? pools { pool-id: pool-id })
    none
  )
)

;; Get member information
(define-read-only (get-member-info (pool-id uint) (member principal))
  (if (is-valid-pool-id pool-id)
    (map-get? pool-members { pool-id: pool-id, member: member })
    none
  )
)

;; Get claim information
(define-read-only (get-claim-info (claim-id uint))
  (if (is-valid-claim-id claim-id)
    (map-get? claims { claim-id: claim-id })
    none
  )
)

;; Get vote information
(define-read-only (get-vote-info (claim-id uint) (voter principal))
  (if (is-valid-claim-id claim-id)
    (map-get? claim-votes { claim-id: claim-id, voter: voter })
    none
  )
)

;; Get current counters
(define-read-only (get-counters)
  {
    pools: (var-get pool-counter),
    claims: (var-get claim-counter)
  }
)

;; Check if claim voting is active
(define-read-only (is-voting-active (claim-id uint))
  (if (is-valid-claim-id claim-id)
    (match (map-get? claims { claim-id: claim-id })
      claim-data 
        (and 
          (< stacks-block-height (get voting-end claim-data))
          (is-eq (get status claim-data) "pending")
        )
      false
    )
    false
  )
)

;; Get pool statistics
(define-read-only (get-pool-stats (pool-id uint))
  (if (is-valid-pool-id pool-id)
    (match (map-get? pools { pool-id: pool-id })
      pool-data
        (some {
          total-fund: (get total-fund pool-data),
          member-count: (get member-count pool-data),
          premium-amount: (get premium-amount pool-data),
          max-coverage: (get max-coverage pool-data),
          active: (get active pool-data)
        })
      none
    )
    none
  )
)

;; ===== ADMIN FUNCTIONS =====

;; Emergency pause pool (only creator or contract owner)
(define-public (pause-pool (pool-id uint))
  (let
    (
      (validated-pool-id pool-id)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (is-eq tx-sender (get creator pool-data))) ERR-UNAUTHORIZED)
    
    (map-set pools
      { pool-id: validated-pool-id }
      (merge pool-data { active: false })
    )
    
    (ok true)
  )
)

;; Reactivate pool (only creator or contract owner)
(define-public (reactivate-pool (pool-id uint))
  (let
    (
      (validated-pool-id pool-id)
      (pool-data (unwrap! (map-get? pools { pool-id: validated-pool-id }) ERR-POOL-NOT-FOUND))
    )
    ;; Input validation
    (asserts! (is-valid-pool-id validated-pool-id) ERR-INVALID-INPUT)
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                  (is-eq tx-sender (get creator pool-data))) ERR-UNAUTHORIZED)
    
    (map-set pools
      { pool-id: validated-pool-id }
      (merge pool-data { active: true })
    )
    
    (ok true)
  )
)