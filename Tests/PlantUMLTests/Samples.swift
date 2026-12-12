// SPDX-License-Identifier: Apache-2.0
import Testing

/// Diagrams that cover each supported family of diagram types.
enum Samples {
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let source: String
        var testDescription: String { name }
    }

    static let sequence = Sample(name: "sequence", source: """
        @startuml
        title Login
        actor User
        participant "Web App" as App
        database DB
        User -> App : login(name, password)
        activate App
        App -> DB : SELECT user
        DB --> App : row
        alt valid
          App --> User : 200 OK
        else invalid
          App --> User : 401
        end
        deactivate App
        note right of DB : Ünïcødé & <xml>
        @enduml
        """)

    static let activity = Sample(name: "activity", source: """
        @startuml
        start
        :Read input;
        if (valid?) then (yes)
          :Render;
          fork
            :SVG;
          fork again
            :PDF;
          end fork
        else (no)
          :Report error;
        endif
        stop
        @enduml
        """)

    static let classDiagram = Sample(name: "class", source: """
        @startuml
        class Renderer {
          +render(source: String) : Artwork
          -cache : [Key: Artwork]
        }
        interface ArtworkStore
        class MemoryArtworkStore
        ArtworkStore <|.. MemoryArtworkStore
        Renderer o-- ArtworkStore
        Renderer ..> Artwork : creates
        @enduml
        """)

    static let component = Sample(name: "component", source: """
        @startuml
        package "App" {
          [UI] --> [Renderer]
        }
        node "Engines" {
          [Renderer] --> [JavaScriptCore]
          [Renderer] --> [Rust bridge]
        }
        database "Store" as S
        [Renderer] ..> S
        @enduml
        """)

    static let state = Sample(name: "state", source: """
        @startuml
        [*] --> Idle
        Idle --> Loading : prewarm
        Loading --> Ready
        state Ready {
          [*] --> Waiting
          Waiting --> Rendering : render
          Rendering --> Waiting
        }
        Ready --> [*] : reset
        @enduml
        """)

    static let useCase = Sample(name: "use case", source: """
        @startuml
        left to right direction
        actor Guest as g
        rectangle Restaurant {
          usecase "Eat Food" as UC1
          usecase "Pay for Food" as UC2
        }
        g --> UC1
        g --> UC2
        @enduml
        """)

    static let mindmap = Sample(name: "mind map", source: """
        @startmindmap
        * Diagrams
        ** Mermaid
        ** PlantUML
        *** Sequence
        *** Class
        left side
        ** Graphviz
        @endmindmap
        """)

    static let gantt = Sample(name: "gantt", source: """
        @startgantt
        Project starts 2026-12-01
        [Spike] lasts 5 days
        [Build] lasts 10 days
        [Build] starts at [Spike]'s end
        [Release] happens at [Build]'s end
        @endgantt
        """)

    static let json = Sample(name: "json", source: """
        @startjson
        {"name": "Swift-PlantUML", "engines": ["JavaScriptCore", "Rust"], "size": {"w": 10, "h": 2}}
        @endjson
        """)

    static let sprites = Sample(name: "sprites", source: """
        @startuml
        sprite $dot {
          FFFFFFFF
          F000000F
          FFFFFFFF
        }
        Alice -> Bob : <$dot> <&heart> <:smile:>
        @enduml
        """)

    static let all = [sequence, activity, classDiagram, component, state, useCase, mindmap, gantt, json, sprites]
}
