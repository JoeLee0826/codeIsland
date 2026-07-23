import SwiftUI

/// Simple test progress view to debug the issue
struct PetProgressView: View {
    var progress: Double
    var filename: String

    var body: some View {
        VStack(spacing: 2) {
            // Filename
            Text(filename)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(maxWidth: 60)

            // Progress bar
            HStack(spacing: 0) {
                // Green part - width based on actual progress
                Rectangle()
                    .fill(Color.green)
                    .frame(width: 40 * progress, height: 4)

                // Gray part
                Rectangle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 40 * (1 - progress), height: 4)
            }
            .cornerRadius(2)
        }
        .padding(4)
        .background(Color.black.opacity(0.8))
        .cornerRadius(6)
        .onAppear {
            print("[DEBUG] PetProgressView progress: \(progress), filename: \(filename)")
        }
    }
}

/// Overlay view that shows progress when pet is processing
struct ProcessingOverlay: View {
    var isProcessing: Bool
    var progress: Double
    var filename: String

    var body: some View {
        ZStack {
            if isProcessing {
                // Position progress bar BELOW pet (positive offset moves down)
                // Pet height is ~38px, offset 35 places it just below the pet
                PetProgressView(progress: progress, filename: filename)
                    .offset(y: 35)  // Move DOWN by 35px (just below 38px tall pet)
                    .onAppear {
                        print("[DEBUG] ProcessingOverlay appeared with isProcessing: \(isProcessing), progress: \(progress)")
                    }
                    .onDisappear {
                        print("[DEBUG] ProcessingOverlay disappeared")
                    }
            }
        }
    }
}
