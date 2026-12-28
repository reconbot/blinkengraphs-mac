//! `blinkengraphs`: the command line. What it does is blinkengraphs-rs's `cli` (docs/adr/0021).

use std::process::ExitCode;

fn main() -> ExitCode {
    let words: Vec<String> = std::env::args().skip(1).collect();
    ExitCode::from(cli::run(&words))
}
