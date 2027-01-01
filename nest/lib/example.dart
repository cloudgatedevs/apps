part of 'store.dart';

Json examplePlan(DateTime now) {
  Json person(String id, String name, String color, String role) => {
    'id': id,
    'name': name,
    'color': color,
    'role': role,
  };
  Json item(
    int offset,
    String time,
    String who,
    String title,
    String place,
    String kind,
  ) => {
    'id': newId(),
    'title': title,
    'time': time,
    'who': who,
    'place': place,
    'kind': kind,
    'done': false,
    'day': dayKey(DateTime(now.year, now.month, now.day + offset)),
  };
  Json list(String id, String name, String who, List<String> labels) => {
    'id': id,
    'name': name,
    'who': who,
    'tasks': labels.map<Json>((s) => {'text': s, 'done': false}).toList(),
  };
  const science = [
    ['What is the centre of an atom called?', 'The nucleus.'],
    ['Which gas do plants take in during photosynthesis?', 'Carbon dioxide.'],
    ['What is the chemical formula for water?', 'H₂O.'],
    ['Which force pulls objects towards Earth?', 'Gravity.'],
    ['Which planet is closest to the Sun?', 'Mercury.'],
    ['What changes a liquid into a gas at its surface?', 'Evaporation.'],
    ['What is the largest organ of the human body?', 'The skin.'],
    ['Which part of a plant takes up water from soil?', 'The roots.'],
    ['What is the process of a gas turning into a liquid?', 'Condensation.'],
    ['Which gas do humans need for respiration?', 'Oxygen.'],
    ['What do we call an animal that only eats plants?', 'A herbivore.'],
    ['What type of energy does a moving object have?', 'Kinetic energy.'],
  ];
  return {
    'people': [
      person('sarah', 'Sarah', '#7041ef', 'Parent'),
      person('james', 'James', '#0587c4', 'Parent'),
      person('ethan', 'Ethan', '#f96a1a', 'Child'),
      person('mia', 'Mia', '#ff499a', 'Child'),
    ],
    'events': [
      item(0, '09:00', 'mia', 'Swim practice', 'School pool', 'swim'),
      {
        ...item(
          0,
          '11:30',
          'ethan',
          'Pack rugby kit',
          'For the first match',
          'kit',
        ),
        'listId': 'kit',
      },
      {
        ...item(
          0,
          '15:00',
          'ethan',
          'Science revision',
          '12 flashcards',
          'study',
        ),
        'deckId': 'science',
      },
      item(1, '10:00', 'sarah', 'Dentist', 'Park Avenue', 'event'),
      item(1, '18:00', 'james', 'Family dinner', 'At home', 'event'),
      item(2, '11:00', 'mia', 'Swim practice', 'School pool', 'swim'),
      item(3, '16:00', 'sarah', 'Team meeting', 'Office', 'event'),
      item(4, '18:30', 'james', 'Movie night', 'Lounge', 'event'),
      item(5, '10:30', 'mia', 'Ballet lesson', 'Studio 2', 'event'),
    ],
    'pending': [
      for (final row in [
        (1, '15:30', 'Home field'),
        (3, '16:00', 'Oakwood'),
        (5, '09:00', 'Riverside'),
      ])
        {
          ...item(row.$1, row.$2, 'ethan', 'Rugby match', row.$3, 'rugby'),
          'source': 'U13 rugby fixtures.pdf',
        },
    ],
    'source': 'U13 rugby fixtures.pdf',
    'read': false,
    'lists': [
      list('kit', 'Pack rugby kit', 'ethan', [
        'Rugby jersey',
        'Shorts and socks',
        'Boots',
        'Mouthguard',
        'Water bottle',
      ]),
      list('holiday', 'Beach holiday', 'sarah', [
        'Sun cream',
        'Towels',
        'Hats',
        'Travel games',
      ]),
      list('swim', 'Swimming bag', 'mia', ['Goggles', 'Cap', 'Towel']),
    ],
    'decks': [
      {
        'id': 'science',
        'name': 'Science revision',
        'who': 'ethan',
        'cards': science
            .map<Json>((q) => {'front': q[0], 'back': q[1]})
            .toList(),
      },
    ],
    'notes': [],
  };
}
