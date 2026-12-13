# Known upstream issues

Bugs in the bundled PlantUML engine that affect Swift-PlantUML, found while
building the example catalogue. They're upstream bugs: the package doesn't
patch the engine. Where the package can help, it reports the problem as a
clear `PlantUMLError`; otherwise the catalogue works around it.

Engine: PlantUML 1.2026.10, JavaScript build (`@plantuml/core` 1.2026.10 from npm), rendered to SVG with `renderToString`. Graph layouts go through Swift-GraphViz.

| # | Issue | Package behaviour or workaround |
|---|---|---|
| 1 | [JavaScript build crashes on a horizontal rule in @startcreole (UnsupportedOperationException: UHorizontalLine)](#1-creole-rule-crash) | Swift-PlantUML reports the crash as `PlantUMLError.parse` at the rule's line and suggests a heading or a blank line. |
| 2 | [`<style>` colour set only inside `@media` crashes with IllegalArgumentException: null/#…](#2-media-only-colour-crash) | Swift-PlantUML reports the crash as `PlantUMLError.parse` at the `@media` line that sets the colour and asks for a light value. |
| 3 | [Dark mode: class generic parameter box stays white, with white text](#3-dark-class-generic) | Setting the class background in `<style>` (`classDiagram { class { BackgroundColor … } }`, with a dark value in `@media`) also colours the generic box. |
| 4 | [Dark mode: Gantt completion bars and task outline keep their light colours](#4-dark-gantt-completion) | Style the bars explicitly: `ganttDiagram { task { BackgroundColor …; LineColor … } undone { BackgroundColor … } }`. |
| 5 | [Regex diagram: named groups keep a light background in dark mode, and their label is drawn outside the image](#5-dark-regex-groups) | None in the package. |
| 6 | [Dark mode: timing diagram highlight caption stays black on the dark highlight](#6-dark-timing-highlight) | The catalogue's timing examples don't use highlight captions. |
| 7 | [Chart: `orientation horizontal` replaces the category names with numbers](#7-chart-horizontal-categories) | The catalogue's charts use the default vertical orientation. |
| 8 | [Timing diagram: `note top of` a participant is not drawn](#8-timing-note-of) | The catalogue's timing examples don't use notes. |
| 9 | [packetdiag: per-field `color` is ignored, and bit 0 is clipped at the left edge](#9-packetdiag-colour-bit0) | The catalogue's packet diagrams colour fields through `<style>` only (`root { LineColor … }`) and don't rely on per-field colours. |
| 10 | [Regex and Salt diagrams ignore diagram-scoped `<style>` rules (Salt ignores `<style>` entirely)](#10-regex-salt-style) | The catalogue's regex and Salt examples keep the default colours and style only their titles with Creole markup. |
| 11 | [EBNF: a rule named `title` becomes the diagram title](#11-ebnf-title-rule) | The catalogue's EBNF examples don't name a rule `title`. |
| 12 | [Style selectors: deployment, IE and Chen diagrams use unexpected diagram names](#12-style-selectors) | The catalogue uses `componentDiagram` for deployment, `classDiagram` for IE and `chenEerDiagram` with `chenEntity`, `chenRelationship` and `chenAttribute` for Chen. |
| 13 | [The diagram type that read the previous diagram is tried first, so an ambiguous source changes type](#13-factory-memory) | Swift-PlantUML renders a three-line sequence diagram between renders, which clears that memory, so every render reads its source like a fresh engine. |

<a id="1-creole-rule-crash"></a>
## 1. JavaScript build crashes on a horizontal rule in @startcreole (UnsupportedOperationException: UHorizontalLine)

```plantuml
@startcreole
The plan
----
The result
@endcreole
```

- Expected: A horizontal line between the two paragraphs, as in the Java build and as `----` draws inside notes and legends.
- Actual: The render fails with `java.lang.UnsupportedOperationException: net.sourceforge.plantuml.klimt.shape.UHorizontalLine`. The same happens for `====`, `....` and titled rules (`== Part two ==`, `-- x --`, `.. x ..`) at the start of a line. Indented rules and rules inside notes and legends render.
- Workaround: Swift-PlantUML reports the crash as `PlantUMLError.parse` at the rule's line and suggests a heading or a blank line. The catalogue's Creole examples don't use rules.

<a id="2-media-only-colour-crash"></a>
## 2. `<style>` colour set only inside `@media` crashes with IllegalArgumentException: null/#…

```plantuml
@startuml
<style>
@media (prefers-color-scheme: dark) {
  sequenceDiagram { FontColor #FFFFFF }
}
</style>
Alice -> Bob : hi
@enduml
```

- Expected: The diagram renders; in light mode the default colour is used, in dark mode `#FFFFFF`.
- Actual: The render fails with `java.lang.IllegalArgumentException: null/#FFFFFF (328)` in light and in dark mode. Both `@media dark` and `@media (prefers-color-scheme: dark)` are affected. It renders once the same property is also set for the same element outside the `@media` block (`sequenceDiagram { FontColor #000000 }`). A later diagram in the same engine instance can change type after the crash, but that is issue 13, not damage from the crash: the class diagram was read before the crash.
- Workaround: Swift-PlantUML reports the crash as `PlantUMLError.parse` at the `@media` line that sets the colour and asks for a light value, and starts the next render in a fresh JavaScript context, as after any engine error. Every catalogue showcase sets each property outside the `@media` block too.

<a id="3-dark-class-generic"></a>
## 3. Dark mode: class generic parameter box stays white, with white text

```plantuml
@startuml
class Box<T>
@enduml
```

- Expected: In dark mode the dashed generic box gets a dark fill (or the text stays dark), so `T` is readable.
- Actual: In dark mode the box keeps `fill="#FFFFFF"` while its text becomes `fill="#FFFFFF"`, so the parameter is invisible.
- Workaround: Setting the class background in `<style>` (`classDiagram { class { BackgroundColor … } }`, with a dark value in `@media`) also colours the generic box. The catalogue's `class/advanced-music-streaming.puml` keeps the default look and is marked `darkSafe: false`.

<a id="4-dark-gantt-completion"></a>
## 4. Dark mode: Gantt completion bars and task outline keep their light colours

```plantuml
@startgantt
[Design] requires 10 days and is 40% completed
@endgantt
```

- Expected: In dark mode the completed part, the remaining part and the outline of the task bar use dark-theme colours that contrast with each other and with the background.
- Actual: The completed part keeps `#E2E2F0` and the outline keeps `#181818` (invisible on a dark background); the remaining part becomes `#000000`.
- Workaround: Style the bars explicitly: `ganttDiagram { task { BackgroundColor …; LineColor … } undone { BackgroundColor … } }`. The catalogue's `gantt/advanced-app-release.puml` keeps the default look and is marked `darkSafe: false`.

<a id="5-dark-regex-groups"></a>
## 5. Regex diagram: named groups keep a light background in dark mode, and their label is drawn outside the image

```plantuml
@startregex
(?<year>\d{4})-(?<month>\d{2})
@endregex
```

- Expected: In dark mode the group box and its name label get a dark fill (or keep dark text). The group name label lies inside the SVG's viewBox.
- Actual: In dark mode the group box and label keep `fill="#E8E8FF"` while the text inside becomes `#FFFFFF`. In both modes the label rectangle is at `y="-10.64"`, above the viewBox, so the top of the group name is cut off when the regex has no title.
- Workaround: None in the package. The catalogue's `regex/advanced-flight-code.puml` is marked `darkSafe: false`, and every regex example has a title, which makes room for the labels.

<a id="6-dark-timing-highlight"></a>
## 6. Dark mode: timing diagram highlight caption stays black on the dark highlight

```plantuml
@startuml
robust "Valve" as V
@0
V is Closed
@10
V is Open
highlight 2 to 8 : Warm-up
@enduml
```

- Expected: In dark mode the caption `Warm-up` uses the dark-theme font colour.
- Actual: The highlight becomes `#111111` but the caption keeps `fill="#000000"`, black on near-black.
- Workaround: The catalogue's timing examples don't use highlight captions.

<a id="7-chart-horizontal-categories"></a>
## 7. Chart: `orientation horizontal` replaces the category names with numbers

```plantuml
@startchart
orientation horizontal
h-axis [Red, Green, Blue]
v-axis 0 --> 10
bar "Count" [3, 7, 5]
@endchart
```

- Expected: Horizontal bars labelled Red, Green and Blue, with a 0–10 value axis.
- Actual: The category axis reads 1, 2, 3 and the value axis 0–100; without `orientation horizontal` the same chart is labelled Red, Green, Blue and 0–10.
- Workaround: The catalogue's charts use the default vertical orientation.

<a id="8-timing-note-of"></a>
## 8. Timing diagram: `note top of` a participant is not drawn

```plantuml
@startuml
robust "Valve" as V
@0
V is Closed
@10
V is Open
note top of V : Opens at ten
@enduml
```

- Expected: A note `Opens at ten` above the Valve line.
- Actual: No error, and no note in the SVG: the text `Opens at ten` doesn't appear.
- Workaround: The catalogue's timing examples don't use notes.

<a id="9-packetdiag-colour-bit0"></a>
## 9. packetdiag: per-field `color` is ignored, and bit 0 is clipped at the left edge

```plantuml
@startpacketdiag
packetdiag {
  colwidth = 8
  0-3: Low [color = pink]
  4-7: High
}
@endpacketdiag
```

- Expected: The `Low` field filled pink; the bit number `0` and the left border fully inside the image.
- Actual: Both fields are filled `#F1F1F1`. The `0` label is at `x="-3.85"` and the first field's border at `x="0"`, so the label and half of the border are cut off.
- Workaround: The catalogue's packet diagrams colour fields through `<style>` only (`root { LineColor … }`) and don't rely on per-field colours.

<a id="10-regex-salt-style"></a>
## 10. Regex and Salt diagrams ignore diagram-scoped `<style>` rules (Salt ignores `<style>` entirely)

```plantuml
@startregex
<style>
regexDiagram {
  LineColor #FF0000
  FontColor #0000FF
}
</style>
ab+c
@endregex

@startsalt
<style>
root {
  LineColor #FF0000
  FontColor #0000FF
}
</style>
{
  Name | "Ada"
  [OK] | [Cancel]
}
@endsalt
```

- Expected: Red lines and blue text in both diagrams.
- Actual: The regex diagram ignores `regexDiagram { … }` (it applies the same properties under `root { … }`). The Salt diagram ignores the `<style>` block entirely, `root` included.
- Workaround: The catalogue's regex and Salt examples keep the default colours and style only their titles with Creole markup.

<a id="11-ebnf-title-rule"></a>
## 11. EBNF: a rule named `title` becomes the diagram title

```plantuml
@startebnf
title = word, { word };
word = "a" | "b";
@endebnf
```

- Expected: Two rules, `title` and `word`.
- Actual: The first line is read as the `title` command: the diagram's title reads `word, { word };` and only the rule `word` is drawn.
- Workaround: The catalogue's EBNF examples don't name a rule `title`.

<a id="12-style-selectors"></a>
## 12. Style selectors: deployment, IE and Chen diagrams use unexpected diagram names

```plantuml
@startuml
<style>
deploymentDiagram {
  node { BackgroundColor #FF0000 }
}
</style>
node Server
@enduml

@startchen
<style>
chenDiagram {
  chenEntity { BackgroundColor #FF0000 }
}
</style>
entity Person {
  Name
}
@endchen
```

- Expected: Either selector applies, or the documentation lists the diagram names `<style>` uses.
- Actual: Neither applies and nothing is reported. Deployment diagrams take `componentDiagram { … }`, Information Engineering entity diagrams take `classDiagram { … }`, and Chen diagrams take `chenEerDiagram { chenEntity { … } }`; `entity { … }` inside `chenEerDiagram` doesn't apply either.
- Workaround: The catalogue uses `componentDiagram` for deployment, `classDiagram` for IE and `chenEerDiagram` with `chenEntity`, `chenRelationship` and `chenAttribute` for Chen.

<a id="13-factory-memory"></a>
## 13. The diagram type that read the previous diagram is tried first, so an ambiguous source changes type

```plantuml
@startuml
class Renderer
interface Store
Renderer o-- Store
@enduml
```

followed, in the same engine instance, by

```plantuml
@startuml
Alice -> Bob : message 0
Alice -> Bob : message 1
Alice -> Bob : message 2
Alice -> Bob : message 3
Alice -> Bob : message 4
Alice -> Bob : message 5
Alice -> Bob : message 6
Alice -> Bob : message 7
@enduml
```

- Expected: The second diagram is a sequence diagram, as it is in a fresh engine instance; the output of a source doesn't depend on what was rendered before.
- Actual: After any class, component, use case or state diagram (with Graphviz or Smetana), the second source becomes a description diagram with two classes and eight links, laid out by Graphviz. `PSystemBuilder` keeps the factory that read the last diagram and tries it first; in the minified build it clears that memory only when the source has fewer than ten lines, so the second source needs ten lines including `@startuml` and `@enduml`. With 1,000 messages, the sequence diagram that PlantUML would reject as too large instead goes to Graphviz, which rejects a drawing larger than its limit.
- Workaround: Swift-PlantUML renders `@startuml / A -> B / @enduml` between renders. It is under ten lines, so PlantUML forgets the factory, and the sequence factory that reads it is the first in the list, so the next render reads its source like a fresh engine.

