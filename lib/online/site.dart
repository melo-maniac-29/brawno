/// The website, and the pages of it the app names. Its address is written here alone, but for
/// Android's own list of links, in the manifest and in the two Kotlin files that receive them.
library;

const website = 'https://brawno.pages.dev';

/// The link to a profile: what my code holds and what "Send this profile" sends.
String profileLink(String handle) => '$website/u/$handle';

/// The link into a planned workout: what "Send the link" shares. The app opens it where the code would be typed.
String meetLink(String code) => '$website/w/$code';

const rulesLink = '$website/rules';

/// Where a code is typed, of a team workout or a trainer: said the same everywhere.
const whereCodesGo = 'You, Friends, Add';
