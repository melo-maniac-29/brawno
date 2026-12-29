mod common;
use common::*;
use fit_core::*;

fn grams(list: &[BodyWeight]) -> Vec<(i64, i64)> {
    list.iter().map(|w| (w.at_ms, w.grams)).collect()
}

#[test]
fn body_weight_is_added_changed_deleted_and_listed_by_time() {
    let mut s = store();
    let late = s.add_body_weight(81_000, 3000).unwrap();
    let early = s.add_body_weight(80_000, 1000).unwrap();
    s.add_body_weight(80_500, 2000).unwrap();
    assert_eq!(
        grams(&s.body_weights(1000, 3000).unwrap()),
        [(1000, 80_000), (2000, 80_500)]
    );
    s.change_body_weight(BodyWeight {
        id: early,
        grams: 79_000,
        at_ms: 4000,
    })
    .unwrap();
    s.delete_body_weight(late).unwrap();
    assert_eq!(
        grams(&s.body_weights(0, i64::MAX).unwrap()),
        [(2000, 80_500), (4000, 79_000)]
    );
}

#[test]
fn a_body_weight_that_cannot_be_true_is_refused() {
    let mut s = store();
    for (grams, at_ms) in [
        (0, 0),
        (-1, 0),
        (1_000_001, 0),
        (80_000, -1),
        (80_000, i64::MAX),
    ] {
        assert!(s.add_body_weight(grams, at_ms).is_err(), "{grams} {at_ms}");
    }
    let id = s.add_body_weight(80_000, 0).unwrap();
    let wrong = |id, grams| BodyWeight {
        id,
        grams,
        at_ms: 0,
    };
    assert!(s.change_body_weight(wrong(id, 0)).is_err());
    assert!(s.change_body_weight(wrong(id + 1, 70_000)).is_err());
    assert!(s.delete_body_weight(id + 1).is_err());
    assert_eq!(s.body_weights(0, i64::MAX).unwrap()[0].grams, 80_000);
}
