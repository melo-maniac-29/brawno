package app.brawno;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import app.talktofit.exerciseplayer.ClipFiles;
import app.talktofit.exerciseplayer.Exercise;
import app.talktofit.exerciseplayer.ExerciseLibrary;
import app.talktofit.exerciseplayer.ExerciseSex;
import app.talktofit.exerciseplayer.Skin;
import java.io.File;
import java.util.Map;
import org.junit.Test;

/**
 * Loads and poses the 3D files that ship in the app with the classes of the player the app is built with,
 * as far as that goes without a graphics card. assets/3d has the layout of the folder on the phone.
 *
 * <p>Not part of ./check, which needs no Android SDK. After an app build: cd android && ./gradlew
 * :app:testDebugUnitTest
 */
public class BundledClipsTest {
    @Test
    public void thePlayerLoadsAndPosesEveryBundledMovement() throws Exception {
        File folder = new File("../../assets/3d");
        ExerciseLibrary library = new ExerciseLibrary(folder);
        int played = 0;
        for (Exercise exercise : library.exercises()) {
            String id = exercise.getId();
            if (!new File(folder, "clips/" + id + "-male.bin").exists()) continue;
            for (ExerciseSex sex : ExerciseSex.values()) {
                // Reads the clip, the rig and the equipment, and refuses a clip made for another rig.
                ClipFiles files = library.files$player(id, sex);
                Skin skin = new Skin(files.getClip(), files.getRig());
                assertEquals(id, exercise.getFrames(), skin.getFrames());
                assertEquals(id, exercise.getFps(), skin.getHeader().getFps());
                assertEquals(id, exercise.getMuscles().size() + 1, skin.getHeader().getCounts().length);
                for (int frame = 0; frame < skin.getFrames(); frame++) {
                    skin.pose(frame, Map.of("good", 1f));
                    skin.bend();
                    for (float point : skin.getPoints()) assertTrue(id + " falls apart", Math.abs(point) < 6);
                }
                byte[] picture = library.picture$player(sex);
                assertEquals((byte) 0xff, picture[0]);
                assertEquals((byte) 0xd8, picture[1]);
            }
            played++;
        }
        assertEquals(10, played);
    }
}
