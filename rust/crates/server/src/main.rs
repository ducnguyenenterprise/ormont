//! Process setup: configuration, logging, the listening socket and a clean stop.

use std::{error::Error, io::IsTerminal, net::SocketAddr, path::PathBuf};

use clap::Parser;
use ormont_server::{Store, router};
use tokio::{net::TcpListener, signal};
use tracing_subscriber::EnvFilter;

/// The Ormont sync server. It stores records sealed on the device and cannot read them.
#[derive(Parser)]
#[command(version)]
struct Config {
    /// Address to listen on. Put a TLS proxy in front before exposing it beyond this machine.
    #[arg(long, env = "ORMONT_ADDR", default_value = "127.0.0.1:8080")]
    addr: SocketAddr,
    /// SQLite database file, created if missing.
    #[arg(long, env = "ORMONT_DB", default_value = "ormont.db")]
    db: PathBuf,
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error + Send + Sync>> {
    let config = Config::parse();
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")),
        )
        .with_ansi(std::io::stdout().is_terminal())
        .init();

    let store = Store::open(&config.db)?;
    let listener = TcpListener::bind(config.addr).await?;
    tracing::info!(addr = %listener.local_addr()?, "listening");
    axum::serve(listener, router(store))
        .with_graceful_shutdown(stop_requested())
        .await?;
    tracing::info!("stopped");
    Ok(())
}

/// Resolves on Ctrl-C or SIGTERM; requests already in flight are then allowed to finish.
async fn stop_requested() {
    let mut terminate = signal::unix::signal(signal::unix::SignalKind::terminate())
        .expect("a SIGTERM handler can be installed");
    tokio::select! {
        _ = signal::ctrl_c() => {}
        _ = terminate.recv() => {}
    }
}
