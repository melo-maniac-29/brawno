/// The units a phone's region uses, for the first start. Liberia and Myanmar are taken to be like
/// the US; Britain weighs in kilograms and measures roads in miles.
({bool pounds, bool miles}) unitsFor(String? country) =>
    (pounds: const {'US', 'LR', 'MM'}.contains(country), miles: const {'US', 'LR', 'MM', 'GB'}.contains(country));
