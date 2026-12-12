// Spike CLI: reads DOT on stdin, writes SVG. Mode "bridge" uses Swift-GraphViz's
// exact render pipeline; mode "raw" uses graphviz-pure directly.
#[path = "../../../../swift-graphviz/Rust/src/render.rs"]
#[allow(dead_code)]
mod render;
#[path = "../../../../swift-graphviz/Rust/src/validate.rs"]
#[allow(dead_code)]
mod validate;
use std::io::Read;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let engine = args.get(1).cloned().unwrap_or("dot".into());
    let mode = std::env::var("GV_MODE").unwrap_or("bridge".into());
    let mut src = String::new();
    std::io::stdin().read_to_string(&mut src).unwrap();
    if mode == "raw" {
        let globals = graphviz_pure::GlobalAttrs { graph: Default::default(), node: Default::default(), edge: Default::default() };
        let r = graphviz_pure::render_dot_all_with_options(&src, &engine, "svg", &globals, graphviz_pure::LayoutOptions::default());
        match r { Ok(o) => print!("{}", o.into_output().into_iter().next().unwrap()), Err(e) => { eprintln!("{}", e.message()); std::process::exit(1) } }
        return;
    }
    let idx = render::ENGINES.iter().skip(1).position(|e| *e == engine).map(|i| i + 1).unwrap_or(1) as u32;
    let options = render::Options { engine: idx, maximum_length: 1 << 22, limits: validate::Limits { maximum_nodes: 5000, maximum_edges: 10000 }, maximum_dimension: 16384.0 };
    match render::render(&src, &options) {
        Ok(o) => print!("{}", o.svg),
        Err(f) => { eprintln!("{:?} {} ({}:{})", f.status, f.message, f.line, f.column); std::process::exit(1) }
    }
}
