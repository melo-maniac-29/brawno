/// What the service sends about plans, for tests.
library;

Map<String, Object?> summary({
  String id = 'p0000000000000000000000000000000',
  String title = 'Ten minutes of legs',
  String author = 'b0000000000000000000000000000000',
  String status = 'listed',
  int days = 1,
  int uses = 0,
  List<int?> week = const [0, null, null, null, null, null, null],
  String exercise = 'bodyweight-squat',
}) => {
  'id': id,
  'title': title,
  'about': 'For anyone.',
  'place': 'none',
  'days': days,
  'uses': uses,
  'version': 1,
  'updated_at': 0,
  'status': status,
  'author': {'id': author, 'handle': 'asha', 'name': 'Asha'},
  'card': {
    'week': week,
    'routines': [
      [
        [exercise, 90, 270],
      ],
    ],
  },
};

Map<String, Object?> detail(Map<String, Object?> summary) => {
  'summary': summary,
  'plan': {
    'format': 1,
    'title': summary['title'],
    'about': summary['about'],
    'place': summary['place'],
    'days': summary['days'],
    'routines': [
      {
        'name': 'Legs',
        'exercises': [
          {
            'id': 'bodyweight-squat',
            'sets': [
              {
                'count': 3,
                'reps': [8, 12],
                'rest': 90,
              },
            ],
          },
        ],
      },
    ],
  },
};
