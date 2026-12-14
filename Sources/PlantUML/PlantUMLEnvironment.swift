// SPDX-License-Identifier: Apache-2.0
import SwiftUI

extension EnvironmentValues {
    /// The renderer for ``PlantUMLView``s that don't name one in their initializer.
    @Entry var plantUMLRenderer: PlantUMLRenderer? = nil
}

extension View {
    /// Uses a renderer for diagram views in this view hierarchy.
    ///
    /// The renderer owns its own cache. A ``PlantUMLView`` uses
    /// this renderer unless its initializer names a renderer other than
    /// ``PlantUMLRenderer/shared``. Without this modifier, views use the shared renderer.
    ///
    /// - Parameter renderer: The renderer to use for descendant diagram views.
    /// - Returns: A view whose diagram views render with `renderer`.
    public func plantUMLRenderer(_ renderer: PlantUMLRenderer) -> some View {
        environment(\.plantUMLRenderer, renderer)
    }
}
