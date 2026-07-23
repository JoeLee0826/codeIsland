import AppKit
import Foundation
import os.log

private let log = Logger(subsystem: "com.codeisland", category: "PetAnimation")

// Notification name for direction changes
extension Notification.Name {
    static let petDirectionChanged = Notification.Name("petDirectionChanged")
}

/// Movement direction for the pet
enum PetDirection {
    case left
    case right
    case stationary
}

/// Movement state for desktop pet
enum PetMovementState {
    case stationary
    case moving(to: CGPoint)
    case beingDragged
    case jumping(to: CGPoint)
}

/// Controls desktop pet movement animation within a bounded area
@MainActor
@Observable
class PetAnimationController {
    var currentPosition: CGPoint = .zero
    var targetPosition: CGPoint = .zero
    var isDragging: Bool = false {
        didSet {
            if isDragging {
                state = .beingDragged
            }
        }
    }

    private(set) var state: PetMovementState = .stationary
    private var currentDirection: PetDirection = .stationary
    private var lastDirectionChange: Date = .distantPast
    private let directionChangeCooldown: TimeInterval = 0.2  // Reduced cooldown for faster response
    private var isResting: Bool = false  // Track if we're in a rest period
    private var restEndTime: Date? = nil  // When the rest period ends

    var movementSpeed: Double = 80.0 // pixels per second (faster for visibility)

    private var timer: Timer?
    private var movementBounds: CGRect = .zero
    private var screen: NSScreen?

    func start(in bounds: CGRect, currentPos: CGPoint) {
        self.movementBounds = bounds
        self.currentPosition = currentPos
        self.targetPosition = currentPos

        // Start movement timer
        startTimer()

        // Start picking targets immediately
        pickRandomTarget()

        log.info("Pet animation started in bounds")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        state = .stationary
        currentDirection = .stationary
        notifyDirectionChanged()
        log.info("Pet animation stopped")
    }

    func jumpToPosition(_ position: CGPoint) {
        self.currentPosition = position
        self.targetPosition = position
        state = .jumping(to: position)

        // Update movement bounds to center around new position
        let boundsWidth: CGFloat = 200  // Smaller bounds for manual positioning
        let boundsHeight: CGFloat = 150
        movementBounds = CGRect(
            x: position.x - boundsWidth / 2,
            y: position.y - boundsHeight / 2,
            width: boundsWidth,
            height: boundsHeight
        )

        // Rest period will be set in tick() when jumping state is processed
    }

    private func startTimer() {
        timer?.invalidate()

        // Run at 60 FPS
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func tick() {
        guard !isDragging else { return }

        // Check if we're in a rest period
        if isResting, let endTime = restEndTime {
            if Date() < endTime {
                // Still resting, don't do anything
                return
            } else {
                // Rest period over
                isResting = false
                restEndTime = nil
            }
        }

        // Handle jumping state - transition directly to rest period
        if case .jumping(let target) = state {
            currentPosition = target
            state = .stationary
            // Enter rest period after manual positioning
            isResting = true
            let restDuration = Double.random(in: 5.0...10.0)
            restEndTime = Date().addingTimeInterval(restDuration)
            currentDirection = .stationary
            notifyDirectionChanged()
            return
        }

        // Handle moving state
        if case .moving(let target) = state {
            animateMove(to: target)
        } else {
            // Stationary and not resting, pick next target
            pickRandomTarget()
        }
    }

    private func animateMove(to target: CGPoint) {
        let delta = CGPoint(
            x: target.x - currentPosition.x,
            y: target.y - currentPosition.y
        )

        let distance = sqrt(delta.x * delta.x + delta.y * delta.y)

        // Move towards target
        if distance < 2 {
            // Reached target
            currentPosition = target

            // Now pick next target (which may include rest)
            pickRandomTarget()
        } else {
            // Move step towards target
            let step = movementSpeed / 60.0 // pixels per frame
            let pct = min(step / distance, 1.0)

            currentPosition = CGPoint(
                x: currentPosition.x + delta.x * pct,
                y: currentPosition.y + delta.y * pct
            )

            // Update direction while moving (no cooldown during active movement)
            let newDirection: PetDirection
            if delta.x < 0 {
                newDirection = .left
            } else if delta.x > 0 {
                newDirection = .right
            } else {
                newDirection = currentDirection  // Keep current direction if only vertical movement
            }

            // Always update direction during movement for immediate response
            if newDirection != currentDirection {
                currentDirection = newDirection
                notifyDirectionChanged()
            }
        }
    }

    private func pickRandomTarget() {
        guard !movementBounds.isEmpty else { return }

        // Reduced rest chance (20% instead of 50%)
        if Double.random(in: 0...1) < 0.2 {
            // Set to stationary and notify
            state = .stationary
            currentDirection = .stationary
            isResting = true

            // Calculate rest end time (shorter rest: 2-4 seconds)
            let restDuration = Double.random(in: 2.0...4.0)
            restEndTime = Date().addingTimeInterval(restDuration)

            notifyDirectionChanged()
            return
        }

        // Pick a random point within bounds
        let randomX = CGFloat.random(in: movementBounds.minX...(movementBounds.maxX - 48))
        let randomY = CGFloat.random(in: movementBounds.minY...(movementBounds.maxY - 48))

        targetPosition = CGPoint(x: randomX, y: randomY)

        // Set moving state
        state = .moving(to: targetPosition)

        // Direction will be updated in animateMove as we move
    }

    private func notifyDirectionChanged() {
        NotificationCenter.default.post(name: .petDirectionChanged, object: currentDirection)
    }

    deinit {
        // Timer will be cleaned up when the controller is released
    }
}
