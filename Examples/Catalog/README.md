# Example catalogue

The official PlantUML examples for Swift-PlantUML: one folder per diagram type,
three examples per type and 26 variations, all original and all rendered by this
package's tests. The gallery app of
[Swift-Diagram-Engine](https://github.com/ThorFuchs/Swift-Diagram-Engine)
(`Apps/DiagramGallery`) copies this folder, so what is here is what the gallery shows.

## Tiers and variations

Every type starts with exactly one example per tier, in this order:

- **simple**: the smallest diagram that shows what the type is for, in the
  default look. A good starting point to copy.
- **advanced**: a realistic, medium-sized diagram that uses the type's
  important features (grouping, notes, labels, several series, …).
- **showcase**: a polished, custom-styled diagram. Most showcases use a
  `<style>` block with the shared palette and an
  `@media (prefers-color-scheme: dark)` block, so they also look right with
  `PlantUMLOptions(dark: true)`.

After the tiers a type can list any number of **variations**: further forms of
the type that the upstream documentation shows, such as 
swimlanes under `activity` or a scatter chart under `chart`. A variation has
no `tier` key, its file is named `<type-id>/variation-<slug>.puml`, and its title names the form first.
The upstream documentation only served as a list of forms; diagrams and data are
our own.

## Types

Sequence, class, activity, use case, component, state, deployment, object,
entity relationship (Information Engineering), mind map, Gantt, timing, WBS,
JSON, YAML, Salt wireframes, network (nwdiag), ArchiMate, chart, entity
relationship (Chen), EBNF, regular expression, packet diagram and Creole text.

The bundled PlantUML build has no chronology, files, board, Git, HCL, wire,
flow, BPM or Ditaa diagrams, and the package refuses includes, so the
catalogue has none of them.

## Manifest

`catalog.json` lists the types from most common to most exotic:

```json
{
  "schemaVersion": 1,
  "engine": "plantuml",
  "tiers": ["simple", "advanced", "showcase"],
  "types": [
    {
      "id": "sequence",
      "title": "Sequence diagram",
      "symbol": "arrow.left.arrow.right",
      "summary": "Messages exchanged between participants over time.",
      "examples": [
        {
          "file": "sequence/simple-coffee-order.puml",
          "tier": "simple",
          "title": "Ordering a flat white",
          "summary": "An actor and two participants trading four messages.",
          "features": ["actor", "messages", "replies", "title"],
          "darkSafe": true
        }
      ]
    }
  ]
}
```

- `symbol` is an SF Symbols 6 name for the type.
- `features` names 2 to 6 syntax features the example shows.
- `darkSafe` is `true` when the example reads well in PlantUML's dark mode.
  It is `false` where the engine keeps a light colour in dark mode (generic
  type parameters, Gantt progress bars, named regex groups).

## Adding an example

1. Write the diagram as `<type-id>/variation-<slug>.puml`, with `@start…` and
   `@end…` lines. Keep it self-contained: no `!include`, no URLs, no images,
   only bundled themes, OpenIconic icons and emoji.
2. Use invented content: no real companies, brands or people. Showcases draw
   from the shared palette (indigo `#4F46E5`, teal `#0D9488`, coral `#F97362`,
   amber `#F59E0B`, violet `#8B5CF6`, slate text `#334155`, soft fills such
   as `#EEF2FF`) with dark-mode values in an `@media` block.
3. List it in `catalog.json` after the tiers. Each type keeps exactly one example per tier.
4. Run the tests: `swift test --filter Catalog` renders every example in
   light mode, and in dark mode where `darkSafe` is `true`;
   `node Tests/Engine/engine-test.mjs` renders them in the Node engine test.
   Look at the result in both modes before setting `darkSafe`.
