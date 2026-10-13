import '../../models/drill.dart';
import 'app_constants.dart';

class DrillsRepository {
  static const List<Drill> allDrills = [
    // SPEED DRILLS
    Drill(
      id: 'speed_01',
      title: '30m Acceleration Sprints',
      categoryAttribute: AppConstants.speed,
      difficulty: 'Intermediate',
      description:
          'High-intensity short sprints focusing on triple extension, aggressive stride push, and quick cadence to build explosive top speed.',
      steps: [
        'Set up markers at 0m, 10m, and 30m.',
        'Adopt a 3-point athletic starting stance.',
        'Explode out of stance driving knees high with torso at 45 degrees for first 10m.',
        'Transition upright at 10m and reach full top-end sprint velocity by 30m.',
        'Walk back slowly for full 90-second recovery between repetitions.'
      ],
      coachingTips: [
        'Keep violent arm swings driving from shoulders, not elbows.',
        'Push the ground away beneath your center of mass.',
        'Maintain relaxed jaw and facial muscles during peak velocity.'
      ],
      equipment: 'Cones, Stopwatch',
      targetMetric: 'Sprint Acceleration & Speed Rate',
      recommendedSetsReps: '5 sets x 30m sprints (90s rest)',
    ),
    Drill(
      id: 'speed_02',
      title: 'High Knees to Sprint Out',
      categoryAttribute: AppConstants.speed,
      difficulty: 'Beginner',
      description:
          'Combines rapid vertical hip flexing drills with an instant transition into an explosive forward acceleration sprint.',
      steps: [
        'Perform high-knee drill in place with fast foot contact for 5 seconds.',
        'On whistle or queue, immediately incline forward and explode into a 15m sprint.',
        'Decelerate smoothly after passing the 15m marker.',
        'Repeat after 60 seconds rest.'
      ],
      coachingTips: [
        'Land on the balls of your feet during high knees.',
        'Keep core tight and erect torso during high knees phase.',
        'Focus on instantaneous transition speed.'
      ],
      equipment: 'Cones',
      targetMetric: 'Stride Frequency & Neural Drive',
      recommendedSetsReps: '4 sets x 15m (60s rest)',
    ),
    Drill(
      id: 'speed_03',
      title: 'Flying 20m Top-Speed Runs',
      categoryAttribute: AppConstants.speed,
      difficulty: 'Advanced',
      description:
          'Designed to isolate maximum velocity by giving a 20m buildup runway followed by a 20m flying sprint section.',
      steps: [
        'Build speed gradually over the first 20m build-up zone.',
        'Hit 100% max velocity right as you cross the flying start gate.',
        'Maintain max speed for 20m with relaxed, fluid stride dynamics.',
        'Coast to a stop over 15-20m deceleration zone.'
      ],
      coachingTips: [
        'Do not tighten up when reaching peak speed.',
        'Focus on fast ground contact time under 0.1 seconds.',
        'Perform only when thoroughly warmed up.'
      ],
      equipment: 'Cones / Timing Lights',
      targetMetric: 'Maximum Velocity (V-max)',
      recommendedSetsReps: '4 sets x 20m Flys (120s rest)',
    ),

    // AGILITY DRILLS
    Drill(
      id: 'agility_01',
      title: '5-10-5 Pro Agility Shuttle',
      categoryAttribute: AppConstants.agility,
      difficulty: 'Intermediate',
      description:
          'Standard benchmark test measuring lateral change of direction speed, low center of gravity, and explosive deceleration.',
      steps: [
        'Start in a 3-point stance over the middle line (0m).',
        'Sprint 5 yards to the right line, touch the ground with right hand.',
        'Plant hard, change direction, and sprint 10 yards to the far left line, touch with left hand.',
        'Plant and sprint 5 yards back across the center finish line.'
      ],
      coachingTips: [
        'Lower your hips and drop center of gravity prior to planting foot.',
        'Drive off the outside foot when changing direction.',
        'Keep eyes up facing forward.'
      ],
      equipment: '3 Cones spaced 5 yards apart',
      targetMetric: 'Lateral Change of Direction Time',
      recommendedSetsReps: '4 reps (2 left, 2 right) (90s rest)',
    ),
    Drill(
      id: 'agility_02',
      title: 'Agility Ladder In-Out Shuffle',
      categoryAttribute: AppConstants.agility,
      difficulty: 'Beginner',
      description:
          'Improves footwork precision, rhythm, and fast ground contact times across complex movement patterns.',
      steps: [
        'Stand facing the agility ladder sideways.',
        'Step lead foot inside the first ladder square followed immediately by trail foot.',
        'Step lead foot outside, then trail foot outside.',
        'Move fluidly down the ladder repeating the In-In-Out-Out pattern.'
      ],
      coachingTips: [
        'Stay light on your toes; avoid heels touching the floor.',
        'Maintain a steady athletic knee bend.',
        'Build rhythm first, then increase speed.'
      ],
      equipment: 'Agility Ladder',
      targetMetric: 'Cadence & Footwork Speed',
      recommendedSetsReps: '6 passes through ladder (45s rest)',
    ),
    Drill(
      id: 'agility_03',
      title: 'T-Test Directional Drill',
      categoryAttribute: AppConstants.agility,
      difficulty: 'Advanced',
      description:
          'Tests multi-directional agility incorporating forward sprint, lateral shuffle left and right, and backpedal speed.',
      steps: [
        'Sprint forward 10 yards from Cone A to Cone B.',
        'Shuffle 5 yards left to Cone C without crossing feet, touch cone base.',
        'Shuffle 10 yards right to Cone D, touch cone base.',
        'Shuffle 5 yards back to center Cone B, then backpedal 10 yards past Cone A.'
      ],
      coachingTips: [
        'Never cross your feet during lateral shuffle phases.',
        'Maintain low athletic crouch during backpedal.',
        'Touch cone bases with leading hand.'
      ],
      equipment: '4 Cones arranged in T shape',
      targetMetric: 'Multi-Planar Agility Rating',
      recommendedSetsReps: '3 sets (90s rest between sets)',
    ),

    // REACTION DRILLS
    Drill(
      id: 'reaction_01',
      title: 'Random Visual Cue Directional Sprint',
      categoryAttribute: AppConstants.reaction,
      difficulty: 'Intermediate',
      description:
          'Trains visual processing speed and instant motor response by reacting to unpredictable direction signals.',
      steps: [
        'Stand in an active athletic stance facing partner/trainer.',
        'Partner signals Left, Right, Forward, or Back using hand or color cone cue.',
        'Instantly burst 3-5 meters in the indicated direction.',
        'Return to center ready position within 3 seconds.'
      ],
      coachingTips: [
        'Avoid static heels; stay bouncing lightly on balls of feet.',
        'React immediately without double-stepping or hesitation.',
        'Keep gaze focused on the cue source.'
      ],
      equipment: 'Color Cones / Hand Cues',
      targetMetric: 'Visual Reaction Latency (ms)',
      recommendedSetsReps: '10 reaction bursts (30s rest)',
    ),
    Drill(
      id: 'reaction_02',
      title: 'Wall Reflex Ball Rebounds',
      categoryAttribute: AppConstants.reaction,
      difficulty: 'Beginner',
      description:
          'Uses a 6-sided reaction ball thrown against a hard wall to build hand-eye coordination and reflex timing.',
      steps: [
        'Stand 2 meters away facing a solid concrete wall.',
        'Throw reaction ball underhand against the wall.',
        'Track unpredictable bounce trajectory and catch with one hand before second bounce.',
        'Alternate lead hands after every throw.'
      ],
      coachingTips: [
        'Soft hands upon catching.',
        'Move your feet quickly to align your body with ball path.',
        'Keep knees bent and eyes tracking the ball.'
      ],
      equipment: '6-Sided Reaction Ball, Wall',
      targetMetric: 'Hand-Eye Reflex Response Time',
      recommendedSetsReps: '3 sets x 15 catches (45s rest)',
    ),

    // ENDURANCE DRILLS
    Drill(
      id: 'endurance_01',
      title: '20m Multi-Stage Shuttle Intervals',
      categoryAttribute: AppConstants.endurance,
      difficulty: 'Intermediate',
      description:
          'Interval shuttle runs targeting aerobic capacity, VO2 max endurance, and repeat sprint ability under fatigue.',
      steps: [
        'Set 2 cones 20 meters apart.',
        'Sprint 20m across, touch line, and sprint back 20m to complete 1 lap.',
        'Complete 5 continuous laps per set at 85% pace.',
        'Rest for 60 seconds and repeat for 4 total sets.'
      ],
      coachingTips: [
        'Control breathing rhythm: inhale nose, exhale mouth.',
        'Pace first two laps to avoid early lactic acid buildup.',
        'Drive hard through the final 5 meters of every lap.'
      ],
      equipment: '2 Cones, Timer',
      targetMetric: 'Repeat Sprint Fatigue Index',
      recommendedSetsReps: '4 sets x 5 laps (60s rest)',
    ),
    Drill(
      id: 'endurance_02',
      title: 'Tabata High-Intensity Circuit',
      categoryAttribute: AppConstants.endurance,
      difficulty: 'Advanced',
      description:
          'Ultra-efficient 4-minute cardio protocol: 20 seconds maximum effort work followed by 10 seconds rest.',
      steps: [
        'Perform 20 seconds max effort Jumping Jacks / Mountain Climbers.',
        'Rest 10 seconds.',
        'Perform 20 seconds max effort Burpees.',
        'Rest 10 seconds.',
        'Repeat for 8 rounds total (4 minutes total duration).'
      ],
      coachingTips: [
        'Give true 100% effort during 20s work windows.',
        'Do not extend rest periods past 10 seconds.',
        'Focus on form even when fatigued.'
      ],
      equipment: 'Timer / Stopwatch',
      targetMetric: 'Anaerobic Capacity & Recovery Speed',
      recommendedSetsReps: '8 rounds (20s work / 10s rest)',
    ),

    // BALANCE DRILLS
    Drill(
      id: 'balance_01',
      title: 'Single-Leg Lateral Hops & Stick',
      categoryAttribute: AppConstants.balance,
      difficulty: 'Intermediate',
      description:
          'Develops dynamic single-leg stabilization, ankle joint strength, and proprioceptive control for landing safety.',
      steps: [
        'Stand on right leg with left foot hovering off ground.',
        'Hop laterally 1 meter to the left, landing cleanly on left leg.',
        'Stick the landing instantly and freeze motion for 3 seconds without touching right foot down.',
        'Hop back to right leg and freeze 3 seconds.',
        'Perform 10 hops per leg.'
      ],
      coachingTips: [
        'Absorb landing impact through knee and hip flexion.',
        'Keep landing knee tracking over second toe.',
        'Engage core to prevent torso sway.'
      ],
      equipment: 'Floor Line / Tape Marker',
      targetMetric: 'Proprioceptive Stabilization Index',
      recommendedSetsReps: '3 sets x 10 hops per side (45s rest)',
    ),
    Drill(
      id: 'balance_02',
      title: 'Y-Balance Star Reach Stance',
      categoryAttribute: AppConstants.balance,
      difficulty: 'Advanced',
      description:
          'Assesses and enhances functional balance reach limits while maintaining stable single-leg support posture.',
      steps: [
        'Balance on right foot at center of star grid.',
        'Reach left foot as far forward as possible without touching weight down.',
        'Return to center, then reach left foot to back-left diagonal.',
        'Return to center, then reach left foot to back-right diagonal.',
        'Switch lead balancing leg.'
      ],
      coachingTips: [
        'Keep standing foot completely flat on the floor.',
        'Perform movement slow and controlled.',
        'Avoid collapsing ankle arch.'
      ],
      equipment: 'Tape grid or floor markers',
      targetMetric: 'Dynamic Reach Balance Distance',
      recommendedSetsReps: '3 rounds per leg (60s rest)',
    ),
  ];

  static List<Drill> getDrillsByAttribute(String attribute) {
    if (attribute == 'All') return allDrills;
    return allDrills
        .where((d) => d.categoryAttribute.toLowerCase() == attribute.toLowerCase())
        .toList();
  }

  static List<Drill> getDrillsByDifficulty(String difficulty) {
    if (difficulty == 'All') return allDrills;
    return allDrills
        .where((d) => d.difficulty.toLowerCase() == difficulty.toLowerCase())
        .toList();
  }
}
