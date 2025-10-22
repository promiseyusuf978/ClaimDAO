;; ClaimDAO - Blockchain Cooperative Insurance Smart Contract
;; A decentralized insurance platform with transparent claim verification

;; Constants and Error Codes
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u1001))
(define-constant ERR_POOL_NOT_FOUND (err u1002))
(define-constant ERR_MEMBER_NOT_FOUND (err u1003))
(define-constant ERR_CLAIM_NOT_FOUND (err u1004))
(define-constant ERR_INSUFFICIENT_FUNDS (err u1005))
(define-constant ERR_INVALID_AMOUNT (err u1006))
(define-constant ERR_POOL_INACTIVE (err u1007))
(define-constant ERR_CLAIM_EXPIRED (err u1008))
(define-constant ERR_ALREADY_VOTED (err u1009))
(define-constant ERR_VOTING_CLOSED (err u1010))
(define-constant ERR_CLAIM_NOT_PENDING (err u1011))
(define-constant ERR_ALREADY_MEMBER (err u1012))
(define-constant ERR_MINIMUM_CONTRIBUTION (err u1013))

;; Pool Status Constants
(define-constant POOL_ACTIVE u1)
(define-constant POOL_INACTIVE u2)
(define-constant POOL_SUSPENDED u3)

;; Claim Status Constants
(define-constant CLAIM_PENDING u1)
(define-constant CLAIM_APPROVED u2)
(define-constant CLAIM_REJECTED u3)
(define-constant CLAIM_PROCESSED u4)

;; Vote Constants
(define-constant VOTE_APPROVE u1)
(define-constant VOTE_REJECT u2)

;; Configuration Constants
(define-constant MINIMUM_POOL_BALANCE u1000000) ;; 1 STX minimum
(define-constant MINIMUM_CONTRIBUTION u100000)  ;; 0.1 STX minimum
(define-constant VOTING_PERIOD_BLOCKS u144)     ;; ~24 hours
(define-constant MINIMUM_VOTES_REQUIRED u3)     ;; Minimum votes to process claim

;; Data Maps

;; Insurance Pools
(define-map pools
    { pool-id: uint }
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        creator: principal,
        total-balance: uint,
        member-count: uint,
        status: uint,
        created-at: uint,
        coverage-limit: uint,
        premium-rate: uint
    }
)

;; Pool Members
(define-map pool-members
    { pool-id: uint, member: principal }
    {
        contribution: uint,
        joined-at: uint,
        claims-submitted: uint,
        votes-cast: uint,
        reward-points: uint,
        is-active: bool
    }
)

;; Member Profiles
(define-map members
    { member: principal }
    {
        total-contributions: uint,
        pools-joined: uint,
        reputation-score: uint,
        registered-at: uint,
        total-claims: uint,
        successful-votes: uint
    }
)

;; Insurance Claims
(define-map claims
    { claim-id: uint }
    {
        pool-id: uint,
        claimant: principal,
        amount: uint,
        description: (string-ascii 500),
        evidence-hash: (string-ascii 64),
        status: uint,
        submitted-at: uint,
        voting-deadline: uint,
        votes-for: uint,
        votes-against: uint,
        total-voters: uint,
        processed-at: (optional uint)
    }
)

;; Claim Votes
(define-map claim-votes
    { claim-id: uint, voter: principal }
    {
        vote: uint,
        voted-at: uint,
        voting-power: uint
    }
)

;; Pool Statistics
(define-map pool-stats
    { pool-id: uint }
    {
        total-claims: uint,
        approved-claims: uint,
        total-payouts: uint,
        success-rate: uint
    }
)

;; Data Variables
(define-data-var next-pool-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var total-pools uint u0)
(define-data-var total-members uint u0)
(define-data-var total-claims uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% platform fee

;; Private Functions

;; Calculate voting power based on contribution
(define-private (calculate-voting-power (pool-id uint) (voter principal))
    (match (map-get? pool-members { pool-id: pool-id, member: voter })
        member-info (get contribution member-info)
        u0
    )
)

;; Check if member exists in pool
(define-private (is-pool-member (pool-id uint) (member principal))
    (is-some (map-get? pool-members { pool-id: pool-id, member: member }))
)

;; Validate pool exists and is active
(define-private (validate-active-pool (pool-id uint))
    (match (map-get? pools { pool-id: pool-id })
        pool-info (if (is-eq (get status pool-info) POOL_ACTIVE)
                      (ok pool-info)
                      ERR_POOL_INACTIVE)
        ERR_POOL_NOT_FOUND
    )
)

;; Update member reputation based on voting accuracy
(define-private (update-member-reputation (member principal) (correct-vote bool))
    (match (map-get? members { member: member })
        member-info
        (let ((current-score (get reputation-score member-info))
              (successful-votes (get successful-votes member-info)))
            (map-set members { member: member }
                (merge member-info {
                    reputation-score: (if correct-vote (+ current-score u10) (if (>= current-score u5) (- current-score u5) u0)),
                    successful-votes: (if correct-vote (+ successful-votes u1) successful-votes)
                })
            )
            (ok true)
        )
        (ok false)
    )
)

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Public Functions

;; Register as a new member
(define-public (register-member)
    (let ((member tx-sender))
        (if (is-some (map-get? members { member: member }))
            ERR_ALREADY_MEMBER
            (begin
                (map-set members { member: member }
                    {
                        total-contributions: u0,
                        pools-joined: u0,
                        reputation-score: u100,
                        registered-at: stacks-block-height,
                        total-claims: u0,
                        successful-votes: u0
                    }
                )
                (var-set total-members (+ (var-get total-members) u1))
                (ok member)
            )
        )
    )
)

;; Create a new insurance pool
(define-public (create-pool (name (string-ascii 50)) (description (string-ascii 200)) (coverage-limit uint) (premium-rate uint))
    (let ((pool-id (var-get next-pool-id))
          (creator tx-sender))
        (begin
            ;; Register creator as member if not already registered
            (if (is-none (map-get? members { member: creator }))
                (unwrap! (register-member) ERR_NOT_AUTHORIZED)
                creator
            )
            
            ;; Create the pool
            (map-set pools { pool-id: pool-id }
                {
                    name: name,
                    description: description,
                    creator: creator,
                    total-balance: u0,
                    member-count: u0,
                    status: POOL_ACTIVE,
                    created-at: stacks-block-height,
                    coverage-limit: coverage-limit,
                    premium-rate: premium-rate
                }
            )
            
            ;; Initialize pool statistics
            (map-set pool-stats { pool-id: pool-id }
                {
                    total-claims: u0,
                    approved-claims: u0,
                    total-payouts: u0,
                    success-rate: u0
                }
            )
            
            ;; Update counters
            (var-set next-pool-id (+ pool-id u1))
            (var-set total-pools (+ (var-get total-pools) u1))
            
            (ok pool-id)
        )
    )
)

;; Join an insurance pool with contribution
(define-public (join-pool (pool-id uint) (contribution uint))
    (let ((member tx-sender))
        (if (< contribution MINIMUM_CONTRIBUTION)
            ERR_MINIMUM_CONTRIBUTION
            (let ((pool-info (unwrap! (validate-active-pool pool-id) ERR_POOL_NOT_FOUND)))
                (if (is-pool-member pool-id member)
                    ERR_ALREADY_MEMBER
                    (begin
                        ;; Register member if not already registered
                        (if (is-none (map-get? members { member: member }))
                            (unwrap! (register-member) ERR_NOT_AUTHORIZED)
                            member
                        )
                        
                        ;; Transfer contribution to contract
                        (try! (stx-transfer? contribution member (as-contract tx-sender)))
                        
                        ;; Add member to pool
                        (map-set pool-members { pool-id: pool-id, member: member }
                            {
                                contribution: contribution,
                                joined-at: stacks-block-height,
                                claims-submitted: u0,
                                votes-cast: u0,
                                reward-points: u0,
                                is-active: true
                            }
                        )
                        
                        ;; Update pool balance and member count
                        (map-set pools { pool-id: pool-id }
                            (merge pool-info {
                                total-balance: (+ (get total-balance pool-info) contribution),
                                member-count: (+ (get member-count pool-info) u1)
                            })
                        )
                        
                        ;; Update member statistics
                        (match (map-get? members { member: member })
                            member-info
                            (map-set members { member: member }
                                (merge member-info {
                                    total-contributions: (+ (get total-contributions member-info) contribution),
                                    pools-joined: (+ (get pools-joined member-info) u1)
                                })
                            )
                            false
                        )
                        
                        (ok true)
                    )
                )
            )
        )
    )
)

;; Submit an insurance claim
(define-public (submit-claim (pool-id uint) (amount uint) (description (string-ascii 500)) (evidence-hash (string-ascii 64)))
    (let ((claimant tx-sender)
          (claim-id (var-get next-claim-id)))
        (if (not (is-pool-member pool-id claimant))
            ERR_MEMBER_NOT_FOUND
            (if (is-eq amount u0)
                ERR_INVALID_AMOUNT
                (let ((pool-info (unwrap! (validate-active-pool pool-id) ERR_POOL_NOT_FOUND)))
                    (if (> amount (get coverage-limit pool-info))
                        ERR_INVALID_AMOUNT
                        (begin
                            ;; Create the claim
                            (map-set claims { claim-id: claim-id }
                                {
                                    pool-id: pool-id,
                                    claimant: claimant,
                                    amount: amount,
                                    description: description,
                                    evidence-hash: evidence-hash,
                                    status: CLAIM_PENDING,
                                    submitted-at: stacks-block-height,
                                    voting-deadline: (+ stacks-block-height VOTING_PERIOD_BLOCKS),
                                    votes-for: u0,
                                    votes-against: u0,
                                    total-voters: u0,
                                    processed-at: none
                                }
                            )
                            
                            ;; Update counters and statistics
                            (var-set next-claim-id (+ claim-id u1))
                            (var-set total-claims (+ (var-get total-claims) u1))
                            
                            ;; Update pool statistics
                            (match (map-get? pool-stats { pool-id: pool-id })
                                stats
                                (map-set pool-stats { pool-id: pool-id }
                                    (merge stats {
                                        total-claims: (+ (get total-claims stats) u1)
                                    })
                                )
                                false
                            )
                            
                            ;; Update member claim count
                            (match (map-get? pool-members { pool-id: pool-id, member: claimant })
                                member-info
                                (map-set pool-members { pool-id: pool-id, member: claimant }
                                    (merge member-info {
                                        claims-submitted: (+ (get claims-submitted member-info) u1)
                                    })
                                )
                                false
                            )
                            
                            ;; Update member total claims
                            (match (map-get? members { member: claimant })
                                member-info
                                (map-set members { member: claimant }
                                    (merge member-info {
                                        total-claims: (+ (get total-claims member-info) u1)
                                    })
                                )
                                false
                            )
                            
                            (ok claim-id)
                        )
                    )
                )
            )
        )
    )
)

;; Vote on a claim
(define-public (vote-on-claim (claim-id uint) (vote uint))
    (let ((voter tx-sender))
        (if (and (not (is-eq vote VOTE_APPROVE)) (not (is-eq vote VOTE_REJECT)))
            ERR_INVALID_AMOUNT
            (match (map-get? claims { claim-id: claim-id })
                claim-info
                (let ((pool-id (get pool-id claim-info)))
                    (if (not (is-pool-member pool-id voter))
                        ERR_MEMBER_NOT_FOUND
                        (if (> stacks-block-height (get voting-deadline claim-info))
                            ERR_VOTING_CLOSED
                            (if (not (is-eq (get status claim-info) CLAIM_PENDING))
                                ERR_CLAIM_NOT_PENDING
                                (if (is-some (map-get? claim-votes { claim-id: claim-id, voter: voter }))
                                    ERR_ALREADY_VOTED
                                    (let ((voting-power (calculate-voting-power pool-id voter)))
                                        (begin
                                            ;; Record the vote
                                            (map-set claim-votes { claim-id: claim-id, voter: voter }
                                                {
                                                    vote: vote,
                                                    voted-at: stacks-block-height,
                                                    voting-power: voting-power
                                                }
                                            )
                                            
                                            ;; Update claim vote counts
                                            (map-set claims { claim-id: claim-id }
                                                (merge claim-info {
                                                    votes-for: (if (is-eq vote VOTE_APPROVE)
                                                                   (+ (get votes-for claim-info) voting-power)
                                                                   (get votes-for claim-info)),
                                                    votes-against: (if (is-eq vote VOTE_REJECT)
                                                                      (+ (get votes-against claim-info) voting-power)
                                                                      (get votes-against claim-info)),
                                                    total-voters: (+ (get total-voters claim-info) u1)
                                                })
                                            )
                                            
                                            ;; Update member vote count
                                            (match (map-get? pool-members { pool-id: pool-id, member: voter })
                                                member-info
                                                (map-set pool-members { pool-id: pool-id, member: voter }
                                                    (merge member-info {
                                                        votes-cast: (+ (get votes-cast member-info) u1),
                                                        reward-points: (+ (get reward-points member-info) u1)
                                                    })
                                                )
                                                false
                                            )
                                            
                                            (ok true)
                                        )
                                    )
                                )
                            )
                        )
                    )
                )
                ERR_CLAIM_NOT_FOUND
            )
        )
    )
)

;; Process a claim after voting period
(define-public (process-claim (claim-id uint))
    (match (map-get? claims { claim-id: claim-id })
        claim-info
        (if (not (is-eq (get status claim-info) CLAIM_PENDING))
            ERR_CLAIM_NOT_PENDING
            (if (<= stacks-block-height (get voting-deadline claim-info))
                ERR_VOTING_CLOSED
                (if (< (get total-voters claim-info) MINIMUM_VOTES_REQUIRED)
                    ERR_VOTING_CLOSED
                    (let ((votes-for (get votes-for claim-info))
                          (votes-against (get votes-against claim-info))
                          (claim-approved (> votes-for votes-against))
                          (pool-id (get pool-id claim-info))
                          (claim-amount (get amount claim-info))
                          (claimant (get claimant claim-info)))
                        (begin
                            ;; Update claim status
                            (map-set claims { claim-id: claim-id }
                                (merge claim-info {
                                    status: (if claim-approved CLAIM_APPROVED CLAIM_REJECTED),
                                    processed-at: (some stacks-block-height)
                                })
                            )
                            
                            ;; If approved, process payout
                            (if claim-approved
                                (match (map-get? pools { pool-id: pool-id })
                                    pool-info
                                    (if (>= (get total-balance pool-info) claim-amount)
                                        (let ((platform-fee (calculate-platform-fee claim-amount))
                                              (payout-amount (- claim-amount platform-fee)))
                                            (begin
                                                ;; Transfer payout to claimant
                                                (try! (as-contract (stx-transfer? payout-amount tx-sender claimant)))
                                                
                                                ;; Transfer platform fee to contract owner
                                                (try! (as-contract (stx-transfer? platform-fee tx-sender CONTRACT_OWNER)))
                                                
                                                ;; Update pool balance
                                                (map-set pools { pool-id: pool-id }
                                                    (merge pool-info {
                                                        total-balance: (- (get total-balance pool-info) claim-amount)
                                                    })
                                                )
                                                
                                                ;; Update pool statistics
                                                (match (map-get? pool-stats { pool-id: pool-id })
                                                    stats
                                                    (map-set pool-stats { pool-id: pool-id }
                                                        (merge stats {
                                                            approved-claims: (+ (get approved-claims stats) u1),
                                                            total-payouts: (+ (get total-payouts stats) claim-amount),
                                                            success-rate: (/ (* (+ (get approved-claims stats) u1) u100)
                                                                            (get total-claims stats))
                                                        })
                                                    )
                                                    false
                                                )
                                                
                                                ;; Update claim status to processed
                                                (map-set claims { claim-id: claim-id }
                                                    (merge claim-info {
                                                        status: CLAIM_PROCESSED
                                                    })
                                                )
                                                
                                                (ok true)
                                            )
                                        )
                                        ERR_INSUFFICIENT_FUNDS
                                    )
                                    ERR_POOL_NOT_FOUND
                                )
                                (ok true)
                            )
                        )
                    )
                )
            )
        )
        ERR_CLAIM_NOT_FOUND
    )
)

;; Read-only functions

;; Get pool information
(define-read-only (get-pool (pool-id uint))
    (map-get? pools { pool-id: pool-id })
)

;; Get member information
(define-read-only (get-member (member principal))
    (map-get? members { member: member })
)

;; Get pool member information
(define-read-only (get-pool-member (pool-id uint) (member principal))
    (map-get? pool-members { pool-id: pool-id, member: member })
)

;; Get claim information
(define-read-only (get-claim (claim-id uint))
    (map-get? claims { claim-id: claim-id })
)

;; Get claim vote
(define-read-only (get-claim-vote (claim-id uint) (voter principal))
    (map-get? claim-votes { claim-id: claim-id, voter: voter })
)

;; Get pool statistics
(define-read-only (get-pool-stats (pool-id uint))
    (map-get? pool-stats { pool-id: pool-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-pools: (var-get total-pools),
        total-members: (var-get total-members),
        total-claims: (var-get total-claims),
        platform-fee-rate: (var-get platform-fee-rate)
    }
)

;; Get next pool ID
(define-read-only (get-next-pool-id)
    (var-get next-pool-id)
)

;; Get next claim ID
(define-read-only (get-next-claim-id)
    (var-get next-claim-id)
)

;; Check if user is pool member
(define-read-only (is-member-of-pool (pool-id uint) (member principal))
    (is-pool-member pool-id member)
)

;; Get member voting power
(define-read-only (get-voting-power (pool-id uint) (member principal))
    (calculate-voting-power pool-id member)
)

