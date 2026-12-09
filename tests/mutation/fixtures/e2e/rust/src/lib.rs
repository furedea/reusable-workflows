pub fn is_adult(age: u32) -> bool {
    age >= 18
}

pub fn double(x: i32) -> i32 {
    x * 2
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adult() {
        assert!(is_adult(30));
    }
}
