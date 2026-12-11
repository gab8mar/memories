#[flutter_rust_bridge::frb(sync)]
pub fn engine_version() -> String {
    "memories-engine 0.1.0".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_engine_version() {
        assert_eq!(engine_version(), "memories-engine 0.1.0");
    }
}
