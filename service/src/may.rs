//! Who may see and do what: every permission is decided here and nowhere else. What a list leaves out
//! (blocked people, followers under 18) is said by its query in `queries/`.
use brawno_api::Status;

/// A signed-in account.
pub struct Who<'a> {
    pub id: &'a str,
    pub adult: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    /// Your own account, profile, lists and plans.
    Manage,
    /// Choose what your public profile says.
    EditProfile,
    See,
    Follow,
    Block,
    Publish,
    Change,
    /// Be counted as training with it.
    Use,
    Report,
    /// Start or join team workouts.
    Start,
    Join,
    /// End it, remove someone, invite.
    Run,
    Invite,
}

/// What it is done to, as the database has it.
pub enum About<'a> {
    Person {
        id: &'a str,
        /// 18 or older, and has saved a profile: nothing is public until someone chooses it.
        public: bool,
        /// Either of the two has blocked the other.
        blocked: bool,
    },
    Plan {
        owner: &'a str,
        status: Status,
        blocked: bool,
    },
    NewPlan,
    NewTeam,
    /// A team workout.
    Team {
        member: bool,
        host: bool,
        /// Not full, the account was not removed, and nobody in it is blocked with them.
        open: bool,
    },
    /// Someone to invite.
    Invitee {
        /// The two follow each other, each as the other can see.
        mutual: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum No {
    SignIn,
    /// Also for what exists and must not be given away.
    NotFound,
    Forbidden,
    AdultsOnly,
}

pub fn may(who: Option<&Who>, action: Action, about: About) -> Result<(), No> {
    use Action::*;
    let me = || who.ok_or(No::SignIn);
    let seen = |yes: bool| if yes { Ok(()) } else { Err(No::NotFound) };
    match about {
        About::Person {
            id,
            public,
            blocked,
        } => {
            let own = who.is_some_and(|w| w.id == id);
            // Without a public profile there is no following by strangers either.
            let open = public && !blocked;
            match action {
                Manage if own => Ok(()),
                // Under 18 nothing of a profile is even stored.
                EditProfile if own => {
                    if me()?.adult {
                        Ok(())
                    } else {
                        Err(No::AdultsOnly)
                    }
                }
                See => seen(own || open),
                Follow if me()?.id != id => seen(open),
                // Anyone can be blocked, seen or not: the answer tells nothing.
                Block if me()?.id != id => Ok(()),
                Report if me()?.id != id => seen(open),
                _ => Err(No::Forbidden),
            }
        }
        About::Plan {
            owner,
            status,
            blocked,
        } => {
            let own = who.is_some_and(|w| w.id == owner);
            // A plan waiting for review opens by its link; it is only not listed.
            let open = !blocked && matches!(status, Status::Listed | Status::Waiting);
            match action {
                // Another's plan answers a change like one that is not there, hidden or not.
                Manage | Change => {
                    me()?;
                    seen(own)
                }
                See => seen(own || open),
                Use => {
                    me()?;
                    seen(own || open)
                }
                Report if me()?.id != owner => seen(open),
                _ => Err(No::Forbidden),
            }
        }
        About::NewPlan => match action {
            Publish if me()?.adult => Ok(()),
            // A published plan shows who made it: that is a public profile.
            Publish => Err(No::AdultsOnly),
            _ => Err(No::Forbidden),
        },
        // Under 18 there are no team workouts: nobody follows them, so no invitation from people
        // followed both ways can exist, and a code alone would let in anyone.
        About::NewTeam => match action {
            Start | Join if me()?.adult => Ok(()),
            Start | Join => Err(No::AdultsOnly),
            _ => Err(No::Forbidden),
        },
        About::Team { member, host, open } => {
            me()?;
            match action {
                Join => seen(member || open),
                See => seen(member),
                Run if host && member => Ok(()),
                // Someone outside learns nothing, not even that it is there.
                Run => {
                    seen(member)?;
                    Err(No::Forbidden)
                }
                _ => Err(No::Forbidden),
            }
        }
        About::Invitee { mutual } => {
            me()?;
            match action {
                Invite => seen(mutual),
                _ => Err(No::Forbidden),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use Action::*;

    const ME: Who = Who {
        id: "me",
        adult: true,
    };
    const CHILD: Who = Who {
        id: "me",
        adult: false,
    };

    fn person(id: &str, public: bool, blocked: bool) -> About<'_> {
        About::Person {
            id,
            public,
            blocked,
        }
    }

    fn plan(owner: &str, status: Status, blocked: bool) -> About<'_> {
        About::Plan {
            owner,
            status,
            blocked,
        }
    }

    #[test]
    fn a_profile_not_chosen_or_across_a_block_is_not_there_for_others() {
        for (public, blocked) in [(false, false), (true, true)] {
            for who in [None, Some(&ME)] {
                assert_eq!(
                    may(who, See, person("other", public, blocked)),
                    Err(No::NotFound)
                );
            }
            assert_eq!(
                may(Some(&ME), Follow, person("other", public, blocked)),
                Err(No::NotFound)
            );
            assert_eq!(
                may(Some(&ME), Report, person("other", public, blocked)),
                Err(No::NotFound)
            );
        }
        assert_eq!(may(None, See, person("other", true, false)), Ok(()));
        assert_eq!(may(Some(&CHILD), See, person("me", false, false)), Ok(()));
        // A child may follow a public profile: nothing of the child is shown by it.
        assert_eq!(
            may(Some(&CHILD), Follow, person("other", true, false)),
            Ok(())
        );
    }

    #[test]
    fn nobody_follows_blocks_or_reports_themselves_or_manages_another() {
        for action in [Follow, Block, Report] {
            assert_eq!(
                may(Some(&ME), action, person("me", true, false)),
                Err(No::Forbidden)
            );
            assert_eq!(
                may(None, action, person("other", true, false)),
                Err(No::SignIn)
            );
        }
        assert_eq!(may(Some(&ME), Manage, person("me", true, false)), Ok(()));
        assert_eq!(
            may(Some(&ME), Manage, person("other", true, false)),
            Err(No::Forbidden)
        );
        assert_eq!(
            may(None, Manage, person("me", true, false)),
            Err(No::Forbidden)
        );
    }

    #[test]
    fn only_the_owner_changes_a_plan() {
        for status in [
            Status::Listed,
            Status::Waiting,
            Status::Hidden,
            Status::Rejected,
        ] {
            assert_eq!(may(Some(&ME), Change, plan("me", status, false)), Ok(()));
            assert_eq!(
                may(Some(&ME), Change, plan("other", status, false)),
                Err(No::NotFound)
            );
            assert_eq!(
                may(None, Change, plan("other", status, false)),
                Err(No::SignIn)
            );
            assert_eq!(may(Some(&ME), See, plan("me", status, false)), Ok(()));
        }
    }

    #[test]
    fn others_see_a_listed_or_waiting_plan_and_no_hidden_one() {
        for (status, seen) in [
            (Status::Listed, Ok(())),
            (Status::Waiting, Ok(())),
            (Status::Hidden, Err(No::NotFound)),
            (Status::Rejected, Err(No::NotFound)),
        ] {
            assert_eq!(may(None, See, plan("other", status, false)), seen);
            assert_eq!(may(Some(&ME), Use, plan("other", status, false)), seen);
            assert_eq!(may(Some(&ME), Report, plan("other", status, false)), seen);
        }
        assert_eq!(
            may(Some(&ME), See, plan("other", Status::Listed, true)),
            Err(No::NotFound)
        );
    }

    #[test]
    fn a_profile_is_for_adults_to_write() {
        assert_eq!(
            may(Some(&ME), EditProfile, person("me", false, false)),
            Ok(())
        );
        assert_eq!(
            may(Some(&CHILD), EditProfile, person("me", false, false)),
            Err(No::AdultsOnly)
        );
        assert_eq!(
            may(Some(&ME), EditProfile, person("other", true, false)),
            Err(No::Forbidden)
        );
    }

    #[test]
    fn team_workouts_are_for_adults_and_their_members() {
        let team = |member, host, open| About::Team { member, host, open };
        assert_eq!(may(Some(&ME), Start, About::NewTeam), Ok(()));
        assert_eq!(
            may(Some(&CHILD), Start, About::NewTeam),
            Err(No::AdultsOnly)
        );
        assert_eq!(may(Some(&CHILD), Join, About::NewTeam), Err(No::AdultsOnly));
        assert_eq!(may(None, Start, About::NewTeam), Err(No::SignIn));
        assert_eq!(may(Some(&ME), Join, team(false, false, true)), Ok(()));
        assert_eq!(
            may(Some(&ME), Join, team(false, false, false)),
            Err(No::NotFound)
        );
        assert_eq!(may(Some(&ME), See, team(true, false, false)), Ok(()));
        assert_eq!(
            may(Some(&ME), See, team(false, true, true)),
            Err(No::NotFound)
        );
        assert_eq!(may(Some(&ME), Run, team(true, true, false)), Ok(()));
        assert_eq!(
            may(Some(&ME), Run, team(true, false, false)),
            Err(No::Forbidden)
        );
        // A host who left runs it no more.
        assert_eq!(
            may(Some(&ME), Run, team(false, true, false)),
            Err(No::NotFound)
        );
        assert_eq!(
            may(Some(&ME), Invite, About::Invitee { mutual: true }),
            Ok(())
        );
        assert_eq!(
            may(Some(&ME), Invite, About::Invitee { mutual: false }),
            Err(No::NotFound)
        );
    }

    #[test]
    fn publishing_is_for_adults() {
        assert_eq!(may(Some(&ME), Publish, About::NewPlan), Ok(()));
        assert_eq!(
            may(Some(&CHILD), Publish, About::NewPlan),
            Err(No::AdultsOnly)
        );
        assert_eq!(may(None, Publish, About::NewPlan), Err(No::SignIn));
    }
}
