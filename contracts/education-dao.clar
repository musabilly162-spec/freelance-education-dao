;; Tokenized Freelance Education DAO
;; A decentralized platform for educators to collaboratively manage course creation and payments

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-MEMBER (err u101))
(define-constant ERR-NOT-MEMBER (err u102))
(define-constant ERR-INSUFFICIENT-TOKENS (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u105))
(define-constant ERR-VOTING-CLOSED (err u106))
(define-constant ERR-VOTING-OPEN (err u107))
(define-constant ERR-ALREADY-VOTED (err u108))
(define-constant ERR-PROPOSAL-NOT-PASSED (err u109))
(define-constant ERR-ALREADY-EXECUTED (err u110))
(define-constant ERR-COURSE-NOT-FOUND (err u111))
(define-constant ERR-COURSE-NOT-ACTIVE (err u112))
(define-constant ERR-INSUFFICIENT-BALANCE (err u113))
(define-constant ERR-INVALID-PERCENTAGE (err u114))
(define-constant ERR-NO-EARNINGS (err u115))

;; Minimum stake required to become a member (in micro-STX)
(define-constant MIN-STAKE u1000000)

;; Minimum tokens required to create a proposal
(define-constant PROPOSAL-THRESHOLD u100)

;; Voting period duration (in blocks)
(define-constant VOTING-PERIOD u1440)

;; Quorum percentage required (50%)
(define-constant QUORUM-PERCENTAGE u50)

;; Data Variables
(define-data-var total-members uint u0)
(define-data-var total-governance-tokens uint u0)
(define-data-var proposal-count uint u0)
(define-data-var course-count uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var creator-revenue-percentage uint u60)
(define-data-var treasury-revenue-percentage uint u40)

;; Data Maps

;; Member information
(define-map members
  principal
  {
    governance-tokens: uint,
    revenue-tokens: uint,
    stake-amount: uint,
    reputation-score: uint,
    join-block: uint,
    total-earned: uint,
    active: bool
  }
)

;; Member earnings pending withdrawal
(define-map member-earnings
  principal
  uint
)

;; Proposal details
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: (string-ascii 20),
    amount-requested: uint,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    passed: bool
  }
)

;; Track who voted on which proposal
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; Course information
(define-map courses
  uint
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    price: uint,
    total-revenue: uint,
    enrollment-count: uint,
    active: bool,
    creation-block: uint
  }
)

;; Course enrollment tracking
(define-map enrollments
  { course-id: uint, student: principal }
  { enrolled-block: uint, amount-paid: uint }
)

;; Read-only functions

(define-read-only (get-member-info (member principal))
  (map-get? members member)
)

(define-read-only (get-member-earnings (member principal))
  (default-to u0 (map-get? member-earnings member))
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-course (course-id uint))
  (map-get? courses course-id)
)

(define-read-only (get-enrollment (course-id uint) (student principal))
  (map-get? enrollments { course-id: course-id, student: student })
)

(define-read-only (get-total-members)
  (var-get total-members)
)

(define-read-only (get-total-governance-tokens)
  (var-get total-governance-tokens)
)

(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

(define-read-only (get-course-count)
  (var-get course-count)
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-revenue-percentages)
  {
    creator-percentage: (var-get creator-revenue-percentage),
    treasury-percentage: (var-get treasury-revenue-percentage)
  }
)

(define-read-only (is-member (account principal))
  (match (map-get? members account)
    member-data (get active member-data)
    false
  )
)

(define-read-only (calculate-voting-power (member principal))
  (match (map-get? members member)
    member-data (get governance-tokens member-data)
    u0
  )
)

(define-read-only (check-quorum (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let
        (
          (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
          (total-tokens (var-get total-governance-tokens))
          (required-votes (/ (* total-tokens QUORUM-PERCENTAGE) u100))
        )
        (>= total-votes required-votes)
      )
    false
  )
)

;; Public functions

;; Join DAO as a member by staking tokens
(define-public (join-dao (stake-amount uint))
  (let
    (
      (caller tx-sender)
      (existing-member (map-get? members caller))
    )
    (asserts! (is-none existing-member) ERR-ALREADY-MEMBER)
    (asserts! (>= stake-amount MIN-STAKE) ERR-INVALID-AMOUNT)
    
    ;; Calculate governance tokens (1:1 ratio with stake)
    (let
      (
        (governance-tokens stake-amount)
      )
      (map-set members caller
        {
          governance-tokens: governance-tokens,
          revenue-tokens: u0,
          stake-amount: stake-amount,
          reputation-score: u100,
          join-block: stacks-block-height,
          total-earned: u0,
          active: true
        }
      )
      (var-set total-members (+ (var-get total-members) u1))
      (var-set total-governance-tokens (+ (var-get total-governance-tokens) governance-tokens))
      (var-set treasury-balance (+ (var-get treasury-balance) stake-amount))
      (ok true)
    )
  )
)

;; Create a new proposal
(define-public (create-proposal 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (proposal-type (string-ascii 20))
    (amount-requested uint)
  )
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) ERR-NOT-MEMBER))
      (voting-power (get governance-tokens member-data))
      (new-proposal-id (+ (var-get proposal-count) u1))
    )
    (asserts! (get active member-data) ERR-NOT-AUTHORIZED)
    (asserts! (>= voting-power PROPOSAL-THRESHOLD) ERR-INSUFFICIENT-TOKENS)
    
    (map-set proposals new-proposal-id
      {
        proposer: caller,
        title: title,
        description: description,
        proposal-type: proposal-type,
        amount-requested: amount-requested,
        votes-for: u0,
        votes-against: u0,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height VOTING-PERIOD),
        executed: false,
        passed: false
      }
    )
    (var-set proposal-count new-proposal-id)
    (ok new-proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) ERR-NOT-MEMBER))
      (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
      (voting-power (get governance-tokens member-data))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: caller }))
    )
    (asserts! (get active member-data) ERR-NOT-AUTHORIZED)
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (asserts! (<= stacks-block-height (get end-block proposal)) ERR-VOTING-CLOSED)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: caller }
      { vote: vote-for, weight: voting-power }
    )
    
    ;; Update proposal vote counts
    (if vote-for
      (map-set proposals proposal-id
        (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
      )
      (map-set proposals proposal-id
        (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
      )
    )
    (ok true)
  )
)

;; Execute a passed proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
      (has-quorum (check-quorum proposal-id))
    )
    (asserts! (> stacks-block-height (get end-block proposal)) ERR-VOTING-OPEN)
    (asserts! (not (get executed proposal)) ERR-ALREADY-EXECUTED)
    (asserts! has-quorum ERR-PROPOSAL-NOT-PASSED)
    
    (let
      (
        (votes-for (get votes-for proposal))
        (votes-against (get votes-against proposal))
        (passed (> votes-for votes-against))
      )
      (map-set proposals proposal-id
        (merge proposal { executed: true, passed: passed })
      )
      
      ;; If passed and requesting funds, allocate from treasury
      (if (and passed (> (get amount-requested proposal) u0))
        (begin
          (asserts! (>= (var-get treasury-balance) (get amount-requested proposal)) ERR-INSUFFICIENT-BALANCE)
          (var-set treasury-balance (- (var-get treasury-balance) (get amount-requested proposal)))
          (ok true)
        )
        (ok true)
      )
    )
  )
)

;; Create a new course
(define-public (create-course
    (title (string-ascii 100))
    (description (string-ascii 500))
    (price uint)
  )
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) ERR-NOT-MEMBER))
      (new-course-id (+ (var-get course-count) u1))
    )
    (asserts! (get active member-data) ERR-NOT-AUTHORIZED)
    (asserts! (> price u0) ERR-INVALID-AMOUNT)
    
    (map-set courses new-course-id
      {
        creator: caller,
        title: title,
        description: description,
        price: price,
        total-revenue: u0,
        enrollment-count: u0,
        active: true,
        creation-block: stacks-block-height
      }
    )
    (var-set course-count new-course-id)
    (ok new-course-id)
  )
)

;; Enroll in a course
(define-public (enroll-in-course (course-id uint))
  (let
    (
      (caller tx-sender)
      (course (unwrap! (map-get? courses course-id) ERR-COURSE-NOT-FOUND))
      (existing-enrollment (map-get? enrollments { course-id: course-id, student: caller }))
      (course-price (get price course))
    )
    (asserts! (get active course) ERR-COURSE-NOT-ACTIVE)
    (asserts! (is-none existing-enrollment) ERR-ALREADY-MEMBER)
    
    ;; Record enrollment
    (map-set enrollments
      { course-id: course-id, student: caller }
      { enrolled-block: stacks-block-height, amount-paid: course-price }
    )
    
    ;; Update course stats
    (map-set courses course-id
      (merge course
        {
          total-revenue: (+ (get total-revenue course) course-price),
          enrollment-count: (+ (get enrollment-count course) u1)
        }
      )
    )
    
    ;; Distribute revenue
    (let
      (
        (creator-share (/ (* course-price (var-get creator-revenue-percentage)) u100))
        (treasury-share (/ (* course-price (var-get treasury-revenue-percentage)) u100))
        (creator (get creator course))
        (current-creator-earnings (default-to u0 (map-get? member-earnings creator)))
      )
      ;; Add earnings to creator
      (map-set member-earnings creator (+ current-creator-earnings creator-share))
      
      ;; Add to treasury
      (var-set treasury-balance (+ (var-get treasury-balance) treasury-share))
      
      ;; Update creator's total earned
      (match (map-get? members creator)
        member-data
          (map-set members creator
            (merge member-data { total-earned: (+ (get total-earned member-data) creator-share) })
          )
        true
      )
      (ok true)
    )
  )
)

;; Claim earnings
(define-public (claim-earnings)
  (let
    (
      (caller tx-sender)
      (earnings (default-to u0 (map-get? member-earnings caller)))
    )
    (asserts! (> earnings u0) ERR-NO-EARNINGS)
    
    ;; Reset earnings
    (map-set member-earnings caller u0)
    
    (ok earnings)
  )
)

;; Update member reputation
(define-public (update-reputation (member principal) (new-score uint))
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members member) ERR-NOT-MEMBER))
    )
    (asserts! (is-eq caller CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-score u1000) ERR-INVALID-AMOUNT)
    
    (map-set members member
      (merge member-data { reputation-score: new-score })
    )
    (ok true)
  )
)

;; Update revenue distribution percentages
(define-public (update-revenue-percentages (creator-pct uint) (treasury-pct uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-eq caller CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (+ creator-pct treasury-pct) u100) ERR-INVALID-PERCENTAGE)
    
    (var-set creator-revenue-percentage creator-pct)
    (var-set treasury-revenue-percentage treasury-pct)
    (ok true)
  )
)

;; Deactivate a course
(define-public (deactivate-course (course-id uint))
  (let
    (
      (caller tx-sender)
      (course (unwrap! (map-get? courses course-id) ERR-COURSE-NOT-FOUND))
    )
    (asserts! (is-eq caller (get creator course)) ERR-NOT-AUTHORIZED)
    
    (map-set courses course-id
      (merge course { active: false })
    )
    (ok true)
  )
)

;; Leave DAO (deactivate membership)
(define-public (leave-dao)
  (let
    (
      (caller tx-sender)
      (member-data (unwrap! (map-get? members caller) ERR-NOT-MEMBER))
    )
    (asserts! (get active member-data) ERR-NOT-AUTHORIZED)
    
    (map-set members caller
      (merge member-data { active: false })
    )
    (ok true)
  )
)

;; title: education-dao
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

