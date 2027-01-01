//! Which plates go on each side of the bar for a weight.
use fit_core::*;

const LB: f64 = 453.59237;

fn lb(pounds: f64) -> i64 {
    (pounds * LB).round() as i64
}

#[test]
fn the_fewest_plates_for_each_side_heaviest_first() {
    let kg = |total| plates(total, 20_000, false);
    assert_eq!(kg(60_000), Some(vec![20_000]));
    assert_eq!(kg(100_000), Some(vec![25_000, 15_000]));
    assert_eq!(kg(47_500), Some(vec![10_000, 2500, 1250]));
    assert_eq!(kg(22_500), Some(vec![1250]));
}

#[test]
fn the_empty_bar_has_none_and_less_than_the_bar_cannot_be_loaded() {
    assert_eq!(plates(20_000, 20_000, false), Some(vec![]));
    assert_eq!(plates(15_000, 20_000, false), None);
    assert_eq!(plates(0, 20_000, false), None);
}

#[test]
fn a_weight_the_plates_do_not_make_has_no_answer() {
    // 1 kg more needs half a kilogram on each side.
    assert_eq!(plates(61_000, 20_000, false), None);
    assert_eq!(plates(60_300, 20_000, false), None);
}

#[test]
fn another_bar_changes_what_goes_on() {
    assert_eq!(plates(60_000, 15_000, false), Some(vec![20_000, 2500]));
    assert_eq!(plates(60_000, 10_000, false), Some(vec![25_000]));
}

#[test]
fn pounds_use_the_plates_of_a_gym_that_has_pounds() {
    let side = plates(lb(135.0), lb(45.0), true).unwrap();
    assert_eq!(side, [lb(45.0)]);
    let side = plates(lb(185.0), lb(45.0), true).unwrap();
    assert_eq!(side, [lb(45.0), lb(25.0)]);
    let side = plates(lb(100.0), lb(45.0), true).unwrap();
    assert_eq!(side, [lb(25.0), lb(2.5)]);
    assert_eq!(plates(lb(101.0), lb(45.0), true), None);
}

#[test]
fn the_bar_is_the_usual_one_until_another_is_chosen_and_again_when_the_unit_changes() {
    let mut s = Store::open(":memory:").unwrap();
    let mut settings = s.settings().unwrap();
    assert_eq!(settings.bar_grams, None);
    assert_eq!(bar_weight(&settings), 20_000);
    settings.bar_grams = Some(15_000);
    let mut settings = s.save_settings(settings).unwrap();
    assert_eq!(bar_weight(&settings), 15_000);
    settings.pounds = true;
    let settings = s.save_settings(settings).unwrap();
    assert_eq!(settings.bar_grams, None);
    assert_eq!(bar_weight(&settings), lb(45.0));
}
