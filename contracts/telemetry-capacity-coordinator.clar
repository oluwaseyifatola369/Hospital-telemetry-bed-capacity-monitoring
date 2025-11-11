;; Hospital Telemetry Bed Capacity Coordinator
;; Smart contract for monitoring bed availability, coordinating patient placement,
;; managing telemetry equipment, optimizing capacity, and ensuring cardiac monitoring

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-bed-not-found (err u102))
(define-constant err-bed-not-available (err u103))
(define-constant err-patient-not-found (err u104))
(define-constant err-equipment-not-found (err u105))
(define-constant err-equipment-in-use (err u106))
(define-constant err-invalid-priority (err u107))
(define-constant err-waitlist-not-found (err u108))

;; Bed status constants
(define-constant bed-available u1)
(define-constant bed-occupied u2)
(define-constant bed-maintenance u3)
(define-constant bed-reserved u4)
(define-constant bed-cleaning u5)

;; Patient priority levels
(define-constant priority-critical u1)
(define-constant priority-high u2)
(define-constant priority-medium u3)
(define-constant priority-low u4)

;; Data Variables
(define-data-var bed-counter uint u0)
(define-data-var patient-counter uint u0)
(define-data-var equipment-counter uint u0)
(define-data-var waitlist-counter uint u0)

;; Data Maps

;; Authorized staff members
(define-map authorized-staff principal bool)

;; Telemetry bed registry
(define-map telemetry-beds
  { bed-id: uint }
  {
    unit-name: (string-ascii 100),
    room-number: (string-ascii 20),
    bed-number: (string-ascii 10),
    telemetry-type: (string-ascii 50),
    monitor-capabilities: (list 10 (string-ascii 50)),
    status: uint,
    current-patient: (optional uint),
    assigned-equipment: (optional uint),
    last-occupied: uint,
    last-cleaned: uint,
    total-admissions: uint,
    is-active: bool
  }
)

;; Patient placement records
(define-map patient-placements
  { patient-id: uint }
  {
    patient-identifier: (string-ascii 50),
    admission-date: uint,
    assigned-bed: uint,
    diagnosis: (string-ascii 200),
    acuity-level: uint,
    cardiac-conditions: (list 5 (string-ascii 100)),
    assigned-by: principal,
    expected-los: uint,
    discharge-date: (optional uint),
    is-active: bool
  }
)

;; Telemetry equipment
(define-map telemetry-equipment
  { equipment-id: uint }
  {
    device-type: (string-ascii 50),
    manufacturer: (string-ascii 100),
    model: (string-ascii 100),
    serial-number: (string-ascii 50),
    purchase-date: uint,
    last-maintenance: uint,
    next-maintenance-due: uint,
    calibration-date: uint,
    status: uint,
    assigned-bed: (optional uint),
    is-functional: bool
  }
)

;; Waitlist for telemetry beds
(define-map bed-waitlist
  { waitlist-id: uint }
  {
    patient-identifier: (string-ascii 50),
    request-time: uint,
    priority: uint,
    requested-by: principal,
    diagnosis: (string-ascii 200),
    cardiac-conditions: (list 5 (string-ascii 100)),
    expected-los: uint,
    assigned: bool,
    assigned-bed: (optional uint)
  }
)

;; Bed transfer history
(define-map transfer-history
  { patient-id: uint, transfer-sequence: uint }
  {
    from-bed: uint,
    to-bed: uint,
    transfer-time: uint,
    reason: (string-ascii 200),
    transferred-by: principal
  }
)

;; Capacity metrics
(define-map unit-capacity
  { unit-name: (string-ascii 100) }
  {
    total-beds: uint,
    occupied-beds: uint,
    available-beds: uint,
    reserved-beds: uint,
    maintenance-beds: uint,
    last-updated: uint
  }
)

;; Public Functions

;; Administrative Functions

(define-public (add-staff-member (staff principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-staff staff true))
  )
)

(define-public (remove-staff-member (staff principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-staff staff false))
  )
)

;; Bed Management

(define-public (register-bed
  (unit-name (string-ascii 100))
  (room-number (string-ascii 20))
  (bed-number (string-ascii 10))
  (telemetry-type (string-ascii 50))
  (capabilities (list 10 (string-ascii 50)))
)
  (let
    (
      (new-bed-id (+ (var-get bed-counter) u1))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (map-set telemetry-beds
      { bed-id: new-bed-id }
      {
        unit-name: unit-name,
        room-number: room-number,
        bed-number: bed-number,
        telemetry-type: telemetry-type,
        monitor-capabilities: capabilities,
        status: bed-available,
        current-patient: none,
        assigned-equipment: none,
        last-occupied: u0,
        last-cleaned: block-height,
        total-admissions: u0,
        is-active: true
      }
    )
    (var-set bed-counter new-bed-id)
    (update-unit-capacity unit-name)
    (ok new-bed-id)
  )
)

(define-public (update-bed-status (bed-id uint) (new-status uint))
  (let
    (
      (bed (unwrap! (map-get? telemetry-beds { bed-id: bed-id }) err-bed-not-found))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (map-set telemetry-beds
      { bed-id: bed-id }
      (merge bed { 
        status: new-status,
        last-cleaned: (if (is-eq new-status bed-available) block-height (get last-cleaned bed))
      })
    )
    (update-unit-capacity (get unit-name bed))
    (ok true)
  )
)

;; Patient Placement

(define-public (admit-patient
  (patient-identifier (string-ascii 50))
  (bed-id uint)
  (diagnosis (string-ascii 200))
  (acuity-level uint)
  (cardiac-conditions (list 5 (string-ascii 100)))
  (expected-los uint)
)
  (let
    (
      (new-patient-id (+ (var-get patient-counter) u1))
      (bed (unwrap! (map-get? telemetry-beds { bed-id: bed-id }) err-bed-not-found))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (asserts! (is-eq (get status bed) bed-available) err-bed-not-available)
    
    ;; Create patient placement record
    (map-set patient-placements
      { patient-id: new-patient-id }
      {
        patient-identifier: patient-identifier,
        admission-date: block-height,
        assigned-bed: bed-id,
        diagnosis: diagnosis,
        acuity-level: acuity-level,
        cardiac-conditions: cardiac-conditions,
        assigned-by: tx-sender,
        expected-los: expected-los,
        discharge-date: none,
        is-active: true
      }
    )
    
    ;; Update bed status
    (map-set telemetry-beds
      { bed-id: bed-id }
      (merge bed {
        status: bed-occupied,
        current-patient: (some new-patient-id),
        last-occupied: block-height,
        total-admissions: (+ (get total-admissions bed) u1)
      })
    )
    
    (var-set patient-counter new-patient-id)
    (update-unit-capacity (get unit-name bed))
    (ok new-patient-id)
  )
)

(define-public (discharge-patient (patient-id uint))
  (let
    (
      (patient (unwrap! (map-get? patient-placements { patient-id: patient-id }) err-patient-not-found))
      (bed-id (get assigned-bed patient))
      (bed (unwrap! (map-get? telemetry-beds { bed-id: bed-id }) err-bed-not-found))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    
    ;; Update patient record
    (map-set patient-placements
      { patient-id: patient-id }
      (merge patient {
        discharge-date: (some block-height),
        is-active: false
      })
    )
    
    ;; Update bed status
    (map-set telemetry-beds
      { bed-id: bed-id }
      (merge bed {
        status: bed-cleaning,
        current-patient: none
      })
    )
    
    (update-unit-capacity (get unit-name bed))
    (ok true)
  )
)

;; Equipment Management

(define-public (register-equipment
  (device-type (string-ascii 50))
  (manufacturer (string-ascii 100))
  (model (string-ascii 100))
  (serial-number (string-ascii 50))
  (purchase-date uint)
)
  (let
    (
      (new-equipment-id (+ (var-get equipment-counter) u1))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (map-set telemetry-equipment
      { equipment-id: new-equipment-id }
      {
        device-type: device-type,
        manufacturer: manufacturer,
        model: model,
        serial-number: serial-number,
        purchase-date: purchase-date,
        last-maintenance: block-height,
        next-maintenance-due: (+ block-height u26280),
        calibration-date: block-height,
        status: bed-available,
        assigned-bed: none,
        is-functional: true
      }
    )
    (var-set equipment-counter new-equipment-id)
    (ok new-equipment-id)
  )
)

(define-public (assign-equipment (equipment-id uint) (bed-id uint))
  (let
    (
      (equipment (unwrap! (map-get? telemetry-equipment { equipment-id: equipment-id }) err-equipment-not-found))
      (bed (unwrap! (map-get? telemetry-beds { bed-id: bed-id }) err-bed-not-found))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (asserts! (is-none (get assigned-bed equipment)) err-equipment-in-use)
    
    (map-set telemetry-equipment
      { equipment-id: equipment-id }
      (merge equipment { assigned-bed: (some bed-id) })
    )
    
    (ok (map-set telemetry-beds
      { bed-id: bed-id }
      (merge bed { assigned-equipment: (some equipment-id) })
    ))
  )
)

;; Waitlist Management

(define-public (add-to-waitlist
  (patient-identifier (string-ascii 50))
  (priority uint)
  (diagnosis (string-ascii 200))
  (cardiac-conditions (list 5 (string-ascii 100)))
  (expected-los uint)
)
  (let
    (
      (new-waitlist-id (+ (var-get waitlist-counter) u1))
    )
    (asserts! (is-authorized-staff tx-sender) err-not-authorized)
    (asserts! (<= priority priority-low) err-invalid-priority)
    
    (map-set bed-waitlist
      { waitlist-id: new-waitlist-id }
      {
        patient-identifier: patient-identifier,
        request-time: block-height,
        priority: priority,
        requested-by: tx-sender,
        diagnosis: diagnosis,
        cardiac-conditions: cardiac-conditions,
        expected-los: expected-los,
        assigned: false,
        assigned-bed: none
      }
    )
    
    (var-set waitlist-counter new-waitlist-id)
    (ok new-waitlist-id)
  )
)

;; Helper Functions

(define-private (update-unit-capacity (unit-name (string-ascii 100)))
  (map-set unit-capacity
    { unit-name: unit-name }
    {
      total-beds: u0,
      occupied-beds: u0,
      available-beds: u0,
      reserved-beds: u0,
      maintenance-beds: u0,
      last-updated: block-height
    }
  )
)

;; Read-only Functions

(define-read-only (get-bed (bed-id uint))
  (map-get? telemetry-beds { bed-id: bed-id })
)

(define-read-only (get-patient (patient-id uint))
  (map-get? patient-placements { patient-id: patient-id })
)

(define-read-only (get-equipment (equipment-id uint))
  (map-get? telemetry-equipment { equipment-id: equipment-id })
)

(define-read-only (get-waitlist-entry (waitlist-id uint))
  (map-get? bed-waitlist { waitlist-id: waitlist-id })
)

(define-read-only (get-unit-capacity (unit-name (string-ascii 100)))
  (map-get? unit-capacity { unit-name: unit-name })
)

(define-read-only (is-authorized-staff (staff principal))
  (default-to false (map-get? authorized-staff staff))
)

(define-read-only (get-bed-counter)
  (ok (var-get bed-counter))
)

(define-read-only (get-patient-counter)
  (ok (var-get patient-counter))
)

(define-read-only (get-equipment-counter)
  (ok (var-get equipment-counter))
)

(define-read-only (get-waitlist-counter)
  (ok (var-get waitlist-counter))
)

;; Initialize contract owner as authorized staff
(map-set authorized-staff contract-owner true)


;; title: telemetry-capacity-coordinator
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

