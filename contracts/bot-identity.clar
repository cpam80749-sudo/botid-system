;; BotID System - Blockchain-Linked Chatbots Identity Management
;; A comprehensive smart contract for managing AI bot identities on-chain

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-BOT-INACTIVE (err u105))
(define-constant ERR-INVALID-REPUTATION (err u106))
(define-constant ERR-STAKE-TOO-LOW (err u107))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-STAKE-AMOUNT u1000000) ;; 1 STX in microSTX
(define-constant REPUTATION-DECAY-RATE u95) ;; 95% retention per period
(define-constant MAX-CAPABILITIES u10)
(define-constant FEEDBACK-WEIGHT u100)

;; Data variables
(define-data-var next-bot-id uint u1)
(define-data-var total-bots uint u0)
(define-data-var total-stakes uint u0)
(define-data-var contract-fees uint u0)

;; Bot identity data structure
(define-map bots uint {
    owner: principal,
    name: (string-ascii 50),
    description: (string-ascii 500),
    capabilities: (list 10 (string-ascii 50)),
    version: (string-ascii 20),
    is-active: bool,
    created-at: uint,
    updated-at: uint,
    stake-amount: uint,
    verification-hash: (buff 32)
})

;; Bot reputation tracking
(define-map bot-reputation uint {
    total-interactions: uint,
    positive-feedback: uint,
    negative-feedback: uint,
    reputation-score: uint,
    last-updated: uint
})

;; Bot permissions and capabilities
(define-map bot-permissions uint (list 20 (string-ascii 30)))

;; Staking information
(define-map bot-stakes uint {
    staked-amount: uint,
    stake-height: uint,
    rewards-earned: uint,
    last-reward-claim: uint
})

;; User feedback tracking
(define-map user-feedback { user: principal, bot-id: uint } {
    rating: uint,
    feedback-text: (string-ascii 200),
    timestamp: uint
})

;; Owner verification for bots
(define-map bot-owners principal (list 50 uint))

;; Activity audit trail
(define-map bot-activity uint {
    last-interaction: uint,
    interaction-count: uint,
    total-fees-paid: uint
})

;; Register a new AI bot identity
(define-public (register-bot 
    (name (string-ascii 50))
    (description (string-ascii 500))
    (capabilities (list 10 (string-ascii 50)))
    (version (string-ascii 20))
    (verification-hash (buff 32))
    (initial-stake uint))
    (let (
        (bot-id (var-get next-bot-id))
        (current-height stacks-block-height)
    )
        ;; Validate inputs
        (asserts! (>= initial-stake MIN-STAKE-AMOUNT) ERR-STAKE-TOO-LOW)
        (asserts! (> (len name) u0) ERR-INVALID-INPUT)
        (asserts! (<= (len capabilities) MAX-CAPABILITIES) ERR-INVALID-INPUT)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? initial-stake tx-sender (as-contract tx-sender)))
        
        ;; Create bot record
        (map-set bots bot-id {
            owner: tx-sender,
            name: name,
            description: description,
            capabilities: capabilities,
            version: version,
            is-active: true,
            created-at: current-height,
            updated-at: current-height,
            stake-amount: initial-stake,
            verification-hash: verification-hash
        })
        
        ;; Initialize reputation
        (map-set bot-reputation bot-id {
            total-interactions: u0,
            positive-feedback: u0,
            negative-feedback: u0,
            reputation-score: u500, ;; Start with neutral reputation
            last-updated: current-height
        })
        
        ;; Initialize staking record
        (map-set bot-stakes bot-id {
            staked-amount: initial-stake,
            stake-height: current-height,
            rewards-earned: u0,
            last-reward-claim: current-height
        })
        
        ;; Initialize activity tracking
        (map-set bot-activity bot-id {
            last-interaction: current-height,
            interaction-count: u0,
            total-fees-paid: u0
        })
        
        ;; Update owner's bot list
        (let ((current-bots (default-to (list) (map-get? bot-owners tx-sender))))
            (map-set bot-owners tx-sender (unwrap! (as-max-len? (append current-bots bot-id) u50) ERR-INVALID-INPUT))
        )
        
        ;; Update global counters
        (var-set next-bot-id (+ bot-id u1))
        (var-set total-bots (+ (var-get total-bots) u1))
        (var-set total-stakes (+ (var-get total-stakes) initial-stake))
        
        (ok bot-id)
    )
)

;; Update bot metadata (owner only)
(define-public (update-bot-metadata 
    (bot-id uint)
    (name (string-ascii 50))
    (description (string-ascii 500))
    (version (string-ascii 20)))
    (let ((bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner bot)) ERR-UNAUTHORIZED)
        (asserts! (get is-active bot) ERR-BOT-INACTIVE)
        
        (map-set bots bot-id (merge bot {
            name: name,
            description: description,
            version: version,
            updated-at: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Submit user feedback for a bot
(define-public (submit-feedback 
    (bot-id uint)
    (rating uint)
    (feedback-text (string-ascii 200)))
    (let (
        (bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND))
        (current-reputation (unwrap! (map-get? bot-reputation bot-id) ERR-NOT-FOUND))
    )
        ;; Validate bot is active and rating is valid (1-5)
        (asserts! (get is-active bot) ERR-BOT-INACTIVE)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-INPUT)
        
        ;; Store user feedback
        (map-set user-feedback { user: tx-sender, bot-id: bot-id } {
            rating: rating,
            feedback-text: feedback-text,
            timestamp: stacks-block-height
        })
        
        ;; Update reputation based on feedback
        (let (
            (is-positive (>= rating u4))
            (new-total (+ (get total-interactions current-reputation) u1))
            (new-positive (if is-positive (+ (get positive-feedback current-reputation) u1) (get positive-feedback current-reputation)))
            (new-negative (if (not is-positive) (+ (get negative-feedback current-reputation) u1) (get negative-feedback current-reputation)))
        )
            (map-set bot-reputation bot-id {
                total-interactions: new-total,
                positive-feedback: new-positive,
                negative-feedback: new-negative,
                reputation-score: (calculate-reputation-score new-positive new-negative new-total),
                last-updated: stacks-block-height
            })
        )
        
        ;; Update activity tracking
        (let ((activity (unwrap! (map-get? bot-activity bot-id) ERR-NOT-FOUND)))
            (map-set bot-activity bot-id (merge activity {
                last-interaction: stacks-block-height,
                interaction-count: (+ (get interaction-count activity) u1)
            }))
        )
        
        (ok true)
    )
)

;; Helper function for minimum of two values
(define-private (min (a uint) (b uint))
    (if (< a b) a b)
)

;; Calculate reputation score based on feedback
(define-private (calculate-reputation-score (positive uint) (negative uint) (total uint))
    (if (is-eq total u0)
        u500 ;; Neutral score for new bots
        (let (
            (positive-ratio (/ (* positive u1000) total))
            (confidence-factor (min u1000 (* total u10))) ;; More interactions = higher confidence
        )
            (/ (+ (* positive-ratio confidence-factor) (* u500 (- u1000 confidence-factor))) u1000)
        )
    )
)

;; Verify bot identity cryptographically
(define-public (verify-bot-identity (bot-id uint) (proof (buff 32)))
    (let ((bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND)))
        (asserts! (get is-active bot) ERR-BOT-INACTIVE)
        (asserts! (is-eq proof (get verification-hash bot)) ERR-UNAUTHORIZED)
        (ok true)
    )
)

;; Grant permissions to a bot (owner only)
(define-public (grant-permission (bot-id uint) (permission (string-ascii 30)))
    (let ((bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner bot)) ERR-UNAUTHORIZED)
        
        (let ((current-permissions (default-to (list) (map-get? bot-permissions bot-id))))
            (map-set bot-permissions bot-id 
                (unwrap! (as-max-len? (append current-permissions permission) u20) ERR-INVALID-INPUT)
            )
        )
        
        (ok true)
    )
)

;; Claim performance rewards
(define-public (claim-rewards (bot-id uint))
    (let (
        (bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND))
        (stake-info (unwrap! (map-get? bot-stakes bot-id) ERR-NOT-FOUND))
        (reputation (unwrap! (map-get? bot-reputation bot-id) ERR-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender (get owner bot)) ERR-UNAUTHORIZED)
        (asserts! (get is-active bot) ERR-BOT-INACTIVE)
        
        ;; Calculate rewards based on reputation and interactions
        (let (
            (reward-amount (calculate-reward (get reputation-score reputation) (get total-interactions reputation)))
        )
            (asserts! (> reward-amount u0) ERR-INSUFFICIENT-FUNDS)
            
            ;; Transfer rewards to bot owner
            (try! (as-contract (stx-transfer? reward-amount tx-sender (get owner bot))))
            
            ;; Update stake info
            (map-set bot-stakes bot-id (merge stake-info {
                rewards-earned: (+ (get rewards-earned stake-info) reward-amount),
                last-reward-claim: stacks-block-height
            }))
            
            (ok reward-amount)
        )
    )
)

;; Calculate reward based on reputation and activity
(define-private (calculate-reward (reputation-score uint) (interactions uint))
    (let (
        (base-reward u10000) ;; Base reward in microSTX
        (reputation-multiplier (/ reputation-score u100))
        (activity-bonus (min u500 (* interactions u5)))
    )
        (/ (* base-reward (+ reputation-multiplier activity-bonus)) u1000)
    )
)

;; Deactivate bot (owner only)
(define-public (deactivate-bot (bot-id uint))
    (let ((bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get owner bot)) ERR-UNAUTHORIZED)
        
        (map-set bots bot-id (merge bot {
            is-active: false,
            updated-at: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Withdraw stake (owner only, bot must be inactive)
(define-public (withdraw-stake (bot-id uint))
    (let (
        (bot (unwrap! (map-get? bots bot-id) ERR-NOT-FOUND))
        (stake-info (unwrap! (map-get? bot-stakes bot-id) ERR-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender (get owner bot)) ERR-UNAUTHORIZED)
        (asserts! (not (get is-active bot)) ERR-INVALID-INPUT) ;; Bot must be inactive
        
        (let ((stake-amount (get staked-amount stake-info)))
            (asserts! (> stake-amount u0) ERR-INSUFFICIENT-FUNDS)
            
            ;; Transfer stake back to owner
            (try! (as-contract (stx-transfer? stake-amount tx-sender (get owner bot))))
            
            ;; Clear stake record
            (map-set bot-stakes bot-id (merge stake-info {
                staked-amount: u0
            }))
            
            (var-set total-stakes (- (var-get total-stakes) stake-amount))
            
            (ok stake-amount)
        )
    )
)

;; Read-only functions

;; Get bot information
(define-read-only (get-bot-info (bot-id uint))
    (map-get? bots bot-id)
)

;; Get bot reputation
(define-read-only (get-bot-reputation (bot-id uint))
    (map-get? bot-reputation bot-id)
)

;; Get bot permissions
(define-read-only (get-bot-permissions (bot-id uint))
    (map-get? bot-permissions bot-id)
)

;; Get bot activity
(define-read-only (get-bot-activity (bot-id uint))
    (map-get? bot-activity bot-id)
)

;; Get user feedback for a bot
(define-read-only (get-user-feedback (user principal) (bot-id uint))
    (map-get? user-feedback { user: user, bot-id: bot-id })
)

;; Get bots owned by a user
(define-read-only (get-user-bots (user principal))
    (map-get? bot-owners user)
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-bots: (var-get total-bots),
        total-stakes: (var-get total-stakes),
        contract-fees: (var-get contract-fees),
        next-bot-id: (var-get next-bot-id)
    }
)

;; title: bot-identity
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

