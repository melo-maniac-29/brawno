package app.brawno;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.json.JSONArray;
import org.junit.Test;

/** The words of a message are made on the phone: which workout is meant, or a general sentence. */
public class PushWordsTest {
    private static final String ME = "me";
    private static final long NOW = 1_000_000_000_000L;
    // Within the day in which a workout can be started.
    private static final long AT = NOW + 20 * 3_600_000L;
    private static final String ID = "c1000000000000000000000000000000";

    private static String meet(String id, String host, String answer, int version, int plan) {
        return "{'id':'" + id + "','host':{'id':'" + host + "','name':'Anu Kurian'},'starts':[[" + AT + ",0]],"
            + "'version':" + version + ",'plan_version':" + plan + ",'people':[{'id':'"
            + (host.equals(ME) ? "anu" : ME) + "','name':'Vishnu M','answer':'" + answer + "'}]}";
    }

    private static JSONArray all(String... meets) throws Exception {
        return new JSONArray("[" + String.join(",", meets) + "]");
    }

    private static String title(String kind, JSONArray now, JSONArray known) {
        Said said = PushWordsKt.pushWords(kind, ME, now, known, false, NOW, at -> "Friday 18:30");
        return said == null ? null : said.getTitle();
    }

    @Test
    public void saysWhoAndWhenWhereOneIsMeant() throws Exception {
        String asked = meet(ID, "anu", "new", 1, 1);
        assertEquals("Anu asks you to train, Friday 18:30", title("asked", all(asked), null));
        assertEquals(
            "Vishnu is coming, Friday 18:30",
            title("answered", all(meet(ID, ME, "yes", 1, 1)), all(meet(ID, ME, "new", 1, 1))));
        assertEquals(
            "Anu moved the workout to Friday 18:30",
            title("changed", all(meet(ID, "anu", "seen", 2, 1)), all(meet(ID, "anu", "yes", 1, 1))));
        assertEquals("Anu cancelled Friday 18:30", title("cancelled", all(), all(meet(ID, "anu", "yes", 1, 1))));
        assertEquals("The workout of Friday 18:30 has started", title("started", all(meet(ID, "anu", "yes", 1, 1)), null));
        assertEquals("open/meet/" + ID,
            PushWordsKt.pushWords("asked", ME, all(asked), null, false, NOW, at -> "x").getOpen());
    }

    @Test
    public void saysAGeneralSentenceWhereItCannotTell() throws Exception {
        assertEquals("Someone asks you to train", title("asked", null, null));
        String other = meet("d1000000000000000000000000000000", "anu", "new", 1, 1);
        assertEquals("Someone asks you to train", title("asked", all(meet(ID, "anu", "new", 1, 1), other), null));
        assertEquals("Someone answered your invitation", title("answered", all(meet(ID, ME, "yes", 1, 1)), null));
        assertEquals("Your trainer changed your plan", title("trainer", null, null));
        assertNull(title("news", null, null));
    }
}
