import UIKit

@MainActor
extension FullKeyboardView {
    /// Crossfade the two contents in place. The dictation key and Done share a center.
    func setRecording(_ recording: Bool) {
        showsRecording = recording
        dismissStyleMenu()
        if recording {
            closeEmojiPanel()
            closeClipboardPanel()
            hideModelNotice()
            hideUndo()
            plane.cancelAllTouches()
            stripView.holdsStill = true
            stripView.isUserInteractionEnabled = false
            stripView.accessibilityElementsHidden = true
            let panel = recordingPanel ?? makeRecordingPanel()
            // A new panel starts in the light palette: give it the keyboard's, dark included.
            panel.palette = palette
            layoutRecordingPanel(panel)
            refreshRecordingPanel()
            panel.layoutIfNeeded()
            animateRecordingTransition {
                panel.alpha = 1
                self.stripView.alpha = 0
                self.hexKey.alpha = 0
            } completion: { [weak self] finished in
                guard finished, let self, self.showsRecording else { return }
                self.stripView.isHidden = true
                self.closeTools(animated: false)
                // Push to talk needs the control in the window until the finger lifts.
                if !self.hexKey.isTracking { self.hexKey.isHidden = true }
            }
        } else if let panel = recordingPanel {
            // A delivered transcript prepares Undo while the strip is hidden. Refresh the
            // incoming contents in place so they share the panel's single crossfade.
            closeTools(animated: false)
            refreshStrip()
            stripView.layoutIfNeeded()
            stripView.isHidden = false
            stripView.isUserInteractionEnabled = true
            stripView.accessibilityElementsHidden = false
            hexKey.isHidden = false
            panel.isUserInteractionEnabled = false
            animateRecordingTransition {
                panel.alpha = 0
                self.stripView.alpha = 1
                self.hexKey.alpha = 1
            } completion: { [weak self, weak panel] finished in
                guard finished, let self, let panel, !self.showsRecording, panel === self.recordingPanel else { return }
                self.stripView.holdsStill = false
                panel.tearDown()
                panel.removeFromSuperview()
                self.recordingPanel = nil
            }
        }
        recordingPanel?.isUserInteractionEnabled = recording
        recordingPanel?.accessibilityElementsHidden = !recording
    }

    func layoutRecordingPanel(_ panel: HexKeyRecordingPanel) {
        let layout = engine.layout
        let metrics = layout.metrics
        panel.frame = CGRect(x: 0, y: metrics.stripTop + appliedLift, width: bounds.width, height: metrics.stripHeight)
        panel.metrics = metrics
        panel.hexOnLeading = layout.hexOnLeading
        panel.contentInset = layout.horizontalInset
        panel.column = layout.isSplit ? layout.liveColumn : nil
        if let key = layout.key(.hex), key.row < 0 {
            panel.controlInset = (layout.hexOnLeading ? key.frame.midX : bounds.width - key.frame.midX) - layout.horizontalInset
        } else {
            panel.controlInset = metrics.side + metrics.dictationDiscDiameter / 2
        }
    }

    private func animateRecordingTransition(
        changes: @escaping () -> Void,
        completion: @escaping (Bool) -> Void
    ) {
        guard window != nil else {
            changes()
            completion(true)
            return
        }
        UIView.animate(withDuration: 0.13, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                       animations: changes, completion: completion)
    }
}
