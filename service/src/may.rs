//! Who may see and do what: every permission is decided here and nowhere else. What a list leaves out
//! (blocked people, followers under 18) is said by its query in `queries/`.
use brawno_api::{shown::Audience, Status};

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
    /// Ask someone to be your client.
    AskClient,
    /// Take someone as your trainer.
    Accept,
    /// One of the parts a profile shows, or keeps to fewer.
    SeeFacts,
    /// What only the trainer of a relation does: see, plan and end as the trainer.
    AsTrainer,
    /// What only its client does: record, choose what is shared and end as the client.
    AsClient,
    /// Start or join team workouts.
    Start,
    Join,
    /// End it, remove someone, invite.
    Run,
    Invite,
    /// Make a planned workout.
    Plan,
    /// Say whether one is coming.
    Answer,
}

/// What it is done to, as the database has it.
pub enum About<'a> {
    Person {
        id: &'a str,
        /// 18 or older, and has saved a profile: nothing is public until someone chooses it.
        public: bool,
        /// Either of the two has blocked the other; for a report, the other has blocked the caller.
        blocked: bool,
    },
    Plan {
        owner: &'a str,
        status: Status,
        blocked: bool,
    },
    NewPlan,
    /// A part of a profile that can itself be seen.
    Part {
        owner: &'a str,
        audience: Audience,
        /// Each of the two follows the other, both as adults.
        friend: bool,
    },
    /// One asking for another client. `most` is what their plan allows.
    Trainer {
        clients: i64,
        most: i64,
    },
    /// An invitation, from the side of the one invited.
    Offer {
        trainer: &'a str,
        trainer_adult: bool,
        blocked: bool,
    },
    Coaching {
        trainer: &'a str,
        client: &'a str,
    },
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
    NewMeet,
    /// A planned workout that is not over or cancelled.
    Meet {
        host: bool,
        /// Asked by name, or has answered by the code.
        asked: bool,
        /// Came with its code, and there is room.
        code: bool,
        /// Either of the caller and the host has blocked the other.
        blocked: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum No {
    SignIn,
    /// Also for what exists and must not be given away.
    NotFound,
    Forbidden,
    AdultsOnly,
    /// As many as there may be.
    Full,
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
        // Only for adults who are signed in, also what is for anyone.
        About::Part {
            owner,
            audience,
            friend,
        } => match action {
            SeeFacts => {
                let me = me()?;
                let allowed = me.id == owner
                    || audience == Audience::Anyone
                    || (audience == Audience::Friends && friend);
                seen(me.adult && allowed)
            }
            _ => Err(No::Forbidden),
        },
        // Under 18, coaching needs a parent's yes, which we cannot ask for yet.
        About::Trainer { clients, most } => match action {
            AskClient if !me()?.adult => Err(No::AdultsOnly),
            AskClient if clients >= most => Err(No::Full),
            AskClient => Ok(()),
            _ => Err(No::Forbidden),
        },
        About::Offer {
            trainer,
            trainer_adult,
            blocked,
        } => match action {
            Accept if !me()?.adult => Err(No::AdultsOnly),
            Accept => seen(me()?.id != trainer && trainer_adult && !blocked),
            _ => Err(No::Forbidden),
        },
        // To anyone else there is no such relation.
        About::Coaching { trainer, client } => {
            let id = me()?.id;
            seen(id == trainer || id == client)?;
            match action {
                AsTrainer if id == trainer => Ok(()),
                AsClient if id == client => Ok(()),
                _ => Err(No::Forbidden),
            }
        }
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
        // As team workouts: for adults only. Asking someone by name is `Invite`.
        About::NewMeet => match action {
            Plan if me()?.adult => Ok(()),
            Plan => Err(No::AdultsOnly),
            _ => Err(No::Forbidden),
        },
        // Whatever is not allowed is not there, so that nobody learns why.
        About::Meet {
            host,
            asked,
            code,
            blocked,
        } => {
            if !me()?.adult {
                return Err(No::AdultsOnly);
            }
            seen((host || asked || code) && !blocked)?;
            match action {
                See | Start => Ok(()),
                Answer => seen(!host),
                Run => seen(host),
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
    fn a_part_of_a_profile_is_for_whom_it_was_chosen() {
        use Audience::*;
        let part = |audience, friend| About::Part {
            owner: "other",
            audience,
            friend,
        };
        for (audience, friend, yes) in [
            (Nobody, true, false),
            (Friends, true, true),
            (Friends, false, false),
            (Anyone, false, true),
        ] {
            let seen = may(Some(&ME), SeeFacts, part(audience, friend));
            assert_eq!(seen.is_ok(), yes, "{audience:?} {friend}");
            assert!(may(Some(&CHILD), SeeFacts, part(audience, friend)).is_err());
            assert!(may(None, SeeFacts, part(audience, friend)).is_err());
        }
        let own = About::Part {
            owner: "me",
            audience: Nobody,
            friend: false,
        };
        assert_eq!(may(Some(&ME), SeeFacts, own), Ok(()));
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
    fn coaching_is_between_two_adults_and_nobody_else() {
        let room = |clients| About::Trainer { clients, most: 2 };
        assert_eq!(may(Some(&ME), AskClient, room(1)), Ok(()));
        assert_eq!(may(Some(&ME), AskClient, room(2)), Err(No::Full));
        assert_eq!(may(Some(&CHILD), AskClient, room(0)), Err(No::AdultsOnly));

        let offer = |trainer, trainer_adult, blocked| About::Offer {
            trainer,
            trainer_adult,
            blocked,
        };
        assert_eq!(may(Some(&ME), Accept, offer("other", true, false)), Ok(()));
        for not in [
            offer("me", true, false),
            offer("other", false, false),
            offer("other", true, true),
        ] {
            assert_eq!(may(Some(&ME), Accept, not), Err(No::NotFound));
        }
        assert_eq!(
            may(Some(&CHILD), Accept, offer("other", true, false)),
            Err(No::AdultsOnly)
        );

        let between = |trainer, client| About::Coaching { trainer, client };
        for action in [AsTrainer, AsClient] {
            assert_eq!(may(Some(&ME), action, between("a", "b")), Err(No::NotFound));
            assert_eq!(may(None, action, between("a", "b")), Err(No::SignIn));
        }
        assert_eq!(may(Some(&ME), AsTrainer, between("me", "b")), Ok(()));
        assert_eq!(may(Some(&ME), AsClient, between("a", "me")), Ok(()));
        assert_eq!(
            may(Some(&ME), AsClient, between("me", "b")),
            Err(No::Forbidden)
        );
        assert_eq!(
            may(Some(&ME), AsTrainer, between("a", "me")),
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
    fn a_planned_workout_is_for_who_is_in_it_and_the_host_alone_runs_it() {
        let meet = |host, asked, code, blocked| About::Meet {
            host,
            asked,
            code,
            blocked,
        };
        assert_eq!(may(Some(&ME), Plan, About::NewMeet), Ok(()));
        assert_eq!(may(Some(&CHILD), Plan, About::NewMeet), Err(No::AdultsOnly));
        for action in [See, Start, Answer, Run] {
            assert_eq!(
                may(Some(&ME), action, meet(false, false, false, false)),
                Err(No::NotFound)
            );
            assert_eq!(
                may(Some(&ME), action, meet(false, true, true, true)),
                Err(No::NotFound)
            );
            assert_eq!(
                may(Some(&CHILD), action, meet(false, true, false, false)),
                Err(No::AdultsOnly)
            );
        }
        for guest in [
            meet(false, true, false, false),
            meet(false, false, true, false),
        ] {
            assert_eq!(may(Some(&ME), Answer, guest), Ok(()));
        }
        assert_eq!(
            may(Some(&ME), Run, meet(false, true, false, false)),
            Err(No::NotFound)
        );
        assert_eq!(may(Some(&ME), Run, meet(true, false, false, false)), Ok(()));
        assert_eq!(
            may(Some(&ME), Answer, meet(true, false, false, false)),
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
