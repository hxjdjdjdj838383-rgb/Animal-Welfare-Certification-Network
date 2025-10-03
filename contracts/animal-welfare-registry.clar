;; Animal Welfare Registry Contract
;; Track humane treatment practices and living conditions from birth to processing
;; Version: 1.0.0

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-animal-not-found (err u102))
(define-constant err-farm-not-found (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-inspection-not-found (err u106))
(define-constant err-invalid-score (err u107))

;; Data Variables
(define-data-var next-animal-id uint u1)
(define-data-var next-farm-id uint u1)
(define-data-var next-inspection-id uint u1)
(define-data-var total-animals uint u0)
(define-data-var total-farms uint u0)
(define-data-var total-inspections uint u0)

;; Data Maps

;; Farm Registry
(define-map farms
    uint ;; farm-id
    {
        name: (string-ascii 100),
        owner: principal,
        location: (string-ascii 200),
        certification-level: (string-ascii 50),
        registration-date: uint,
        active: bool,
        welfare-score: uint,
        animal-count: uint
    }
)

;; Animal Registry
(define-map animals
    uint ;; animal-id
    {
        farm-id: uint,
        species: (string-ascii 50),
        breed: (string-ascii 50),
        birth-date: uint,
        registration-date: uint,
        current-welfare-score: uint,
        living-conditions: (string-ascii 100),
        health-status: (string-ascii 50),
        treatment-history: (list 10 (string-ascii 100)),
        processed: bool,
        processing-date: (optional uint)
    }
)

;; Inspection Records
(define-map inspections
    uint ;; inspection-id
    {
        farm-id: uint,
        inspector: principal,
        inspection-date: uint,
        welfare-score: uint,
        conditions-rating: uint,
        compliance-notes: (string-ascii 500),
        passed: bool,
        next-inspection-due: uint
    }
)

;; Welfare Events Log
(define-map welfare-events
    { animal-id: uint, event-id: uint }
    {
        event-type: (string-ascii 50),
        timestamp: uint,
        description: (string-ascii 200),
        welfare-impact: int,
        recorded-by: principal
    }
)

;; Farm lookup by owner
(define-map farm-by-owner
    principal
    uint
)

;; Animal event counter
(define-map animal-event-count
    uint ;; animal-id
    uint ;; event-count
)

;; Read-only functions

(define-read-only (get-farm (farm-id uint))
    (map-get? farms farm-id)
)

(define-read-only (get-animal (animal-id uint))
    (map-get? animals animal-id)
)

(define-read-only (get-inspection (inspection-id uint))
    (map-get? inspections inspection-id)
)

(define-read-only (get-farm-by-owner (owner principal))
    (match (map-get? farm-by-owner owner)
        farm-id (map-get? farms farm-id)
        none
    )
)

(define-read-only (get-animal-welfare-score (animal-id uint))
    (match (map-get? animals animal-id)
        animal (ok (get current-welfare-score animal))
        (err err-animal-not-found)
    )
)

(define-read-only (get-farm-welfare-score (farm-id uint))
    (match (map-get? farms farm-id)
        farm (ok (get welfare-score farm))
        (err err-farm-not-found)
    )
)

(define-read-only (get-total-stats)
    {
        total-animals: (var-get total-animals),
        total-farms: (var-get total-farms),
        total-inspections: (var-get total-inspections)
    }
)

(define-read-only (get-welfare-event (animal-id uint) (event-id uint))
    (map-get? welfare-events { animal-id: animal-id, event-id: event-id })
)

(define-read-only (get-animal-event-count (animal-id uint))
    (default-to u0 (map-get? animal-event-count animal-id))
)

;; Public functions

;; Register a new farm
(define-public (register-farm 
    (name (string-ascii 100))
    (location (string-ascii 200))
    (certification-level (string-ascii 50))
)
    (let 
        (
            (farm-id (var-get next-farm-id))
        )
        (asserts! (> (len name) u0) (err err-invalid-input))
        (asserts! (> (len location) u0) (err err-invalid-input))
        (asserts! (is-none (map-get? farm-by-owner tx-sender)) (err err-already-exists))
        
        (map-set farms farm-id
            {
                name: name,
                owner: tx-sender,
                location: location,
                certification-level: certification-level,
                registration-date: stacks-block-height,
                active: true,
                welfare-score: u0,
                animal-count: u0
            }
        )
        
        (map-set farm-by-owner tx-sender farm-id)
        (var-set next-farm-id (+ farm-id u1))
        (var-set total-farms (+ (var-get total-farms) u1))
        
        (ok farm-id)
    )
)

;; Register a new animal
(define-public (register-animal
    (farm-id uint)
    (species (string-ascii 50))
    (breed (string-ascii 50))
    (birth-date uint)
    (living-conditions (string-ascii 100))
)
    (let
        (
            (animal-id (var-get next-animal-id))
            (farm (unwrap! (map-get? farms farm-id) (err err-farm-not-found)))
        )
        (asserts! (is-eq (get owner farm) tx-sender) (err err-unauthorized))
        (asserts! (> (len species) u0) (err err-invalid-input))
        (asserts! (> (len breed) u0) (err err-invalid-input))
        (asserts! (<= birth-date stacks-block-height) (err err-invalid-input))
        
        (map-set animals animal-id
            {
                farm-id: farm-id,
                species: species,
                breed: breed,
                birth-date: birth-date,
                registration-date: stacks-block-height,
                current-welfare-score: u50, ;; Default starting score
                living-conditions: living-conditions,
                health-status: "healthy",
                treatment-history: (list),
                processed: false,
                processing-date: none
            }
        )
        
        ;; Update farm animal count
        (map-set farms farm-id
            (merge farm { animal-count: (+ (get animal-count farm) u1) })
        )
        
        ;; Initialize event counter
        (map-set animal-event-count animal-id u0)
        
        (var-set next-animal-id (+ animal-id u1))
        (var-set total-animals (+ (var-get total-animals) u1))
        
        (ok animal-id)
    )
)

;; Update animal welfare score
(define-public (update-welfare-score
    (animal-id uint)
    (new-score uint)
    (reason (string-ascii 200))
)
    (let
        (
            (animal (unwrap! (map-get? animals animal-id) (err err-animal-not-found)))
            (farm (unwrap! (map-get? farms (get farm-id animal)) (err err-farm-not-found)))
        )
        (asserts! (is-eq (get owner farm) tx-sender) (err err-unauthorized))
        (asserts! (<= new-score u100) (err err-invalid-score))
        
        ;; Update animal score
        (map-set animals animal-id
            (merge animal { current-welfare-score: new-score })
        )
        
        ;; Log welfare event
        (try! (log-welfare-event animal-id "score-update" reason (to-int new-score)))
        
        (ok true)
    )
)

;; Conduct farm inspection
(define-public (conduct-inspection
    (farm-id uint)
    (welfare-score uint)
    (conditions-rating uint)
    (compliance-notes (string-ascii 500))
    (passed bool)
)
    (let
        (
            (inspection-id (var-get next-inspection-id))
            (farm (unwrap! (map-get? farms farm-id) (err err-farm-not-found)))
        )
        ;; Only contract owner can conduct inspections
        (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
        (asserts! (<= welfare-score u100) (err err-invalid-score))
        (asserts! (<= conditions-rating u10) (err err-invalid-input))
        
        ;; Record inspection
        (map-set inspections inspection-id
            {
                farm-id: farm-id,
                inspector: tx-sender,
                inspection-date: stacks-block-height,
                welfare-score: welfare-score,
                conditions-rating: conditions-rating,
                compliance-notes: compliance-notes,
                passed: passed,
                next-inspection-due: (+ stacks-block-height u52560) ;; ~1 year from now
            }
        )
        
        ;; Update farm welfare score
        (map-set farms farm-id
            (merge farm { welfare-score: welfare-score })
        )
        
        (var-set next-inspection-id (+ inspection-id u1))
        (var-set total-inspections (+ (var-get total-inspections) u1))
        
        (ok inspection-id)
    )
)

;; Log welfare event for an animal
(define-public (log-welfare-event
    (animal-id uint)
    (event-type (string-ascii 50))
    (description (string-ascii 200))
    (welfare-impact int)
)
    (let
        (
            (animal (unwrap! (map-get? animals animal-id) (err err-animal-not-found)))
            (farm (unwrap! (map-get? farms (get farm-id animal)) (err err-farm-not-found)))
            (event-count (get-animal-event-count animal-id))
            (next-event-id (+ event-count u1))
        )
        (asserts! (is-eq (get owner farm) tx-sender) (err err-unauthorized))
        
        (map-set welfare-events
            { animal-id: animal-id, event-id: next-event-id }
            {
                event-type: event-type,
                timestamp: stacks-block-height,
                description: description,
                welfare-impact: welfare-impact,
                recorded-by: tx-sender
            }
        )
        
        ;; Update event counter
        (map-set animal-event-count animal-id next-event-id)
        
        (ok next-event-id)
    )
)

;; Mark animal as processed
(define-public (mark-animal-processed (animal-id uint))
    (let
        (
            (animal (unwrap! (map-get? animals animal-id) (err err-animal-not-found)))
            (farm (unwrap! (map-get? farms (get farm-id animal)) (err err-farm-not-found)))
        )
        (asserts! (is-eq (get owner farm) tx-sender) (err err-unauthorized))
        (asserts! (not (get processed animal)) (err err-invalid-input))
        
        (map-set animals animal-id
            (merge animal 
                { 
                    processed: true, 
                    processing-date: (some stacks-block-height)
                }
            )
        )
        
        ;; Log processing event
        (try! (log-welfare-event animal-id "processed" "Animal processed for consumption" 0))
        
        (ok true)
    )
)

;; Update farm certification level
(define-public (update-farm-certification
    (farm-id uint)
    (new-certification (string-ascii 50))
)
    (let
        (
            (farm (unwrap! (map-get? farms farm-id) (err err-farm-not-found)))
        )
        (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
        
        (map-set farms farm-id
            (merge farm { certification-level: new-certification })
        )
        
        (ok true)
    )
)

;; Deactivate farm
(define-public (deactivate-farm (farm-id uint))
    (let
        (
            (farm (unwrap! (map-get? farms farm-id) (err err-farm-not-found)))
        )
        (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
        
        (map-set farms farm-id
            (merge farm { active: false })
        )
        
        (ok true)
    )
)

;; title: animal-welfare-registry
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

