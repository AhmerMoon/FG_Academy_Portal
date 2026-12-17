import 'package:academy_portal/services/printables_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('printable copies count only students taking the selected subject', () {
    final choices = applyPrintableSubjectCopyCounts(
      batches: [
        {'id': '9B', 'class_level': 9},
        {'id': '9G', 'class_level': 9},
        {'id': '11B', 'class_level': 11},
        {'id': '11G', 'class_level': 11},
        {'id': '12B', 'class_level': 12},
        {'id': '12G', 'class_level': 12},
      ],
      students: [
        {
          'batch_id': '9B',
          'stream': ['Phy', 'Chem', 'Math', 'Eng', 'Comp'],
        },
        {
          'batch_id': '9G',
          'stream': ['Phy', 'Chem', 'Math', 'Eng', 'Bio'],
        },
        {
          'batch_id': '9G',
          'stream': ['Phy', 'Chem', 'Math', 'Eng', 'Bio'],
        },
        {
          'batch_id': '11B',
          'stream': ['Phy', 'Math', 'Eng', 'Comp'],
        },
        {
          'batch_id': '11G',
          'stream': ['Phy', 'Chem', 'Eng', 'Bio'],
        },
        {
          'batch_id': '11G',
          'stream': ['Phy', 'Chem', 'Math', 'Eng'],
        },
        {
          'batch_id': '12B',
          'stream': ['Phy', 'Math', 'Eng', 'Comp'],
        },
        {
          'batch_id': '12G',
          'stream': ['Phy', 'Chem', 'Eng', 'Bio'],
        },
      ],
      choices: [
        {'batch_id': '9B', 'subject_code': 'Comp'},
        {'batch_id': '9B', 'subject_code': 'Bio'},
        {'batch_id': '9B', 'subject_code': 'Phy'},
        {'batch_id': '11B', 'subject_code': 'Chem'},
        {'batch_id': '11B', 'subject_code': 'Bio'},
        {'batch_id': '11B', 'subject_code': 'Comp'},
        {'batch_id': '11B', 'subject_code': 'Math'},
        {'batch_id': '11B', 'subject_code': 'Phy'},
        {'batch_id': '12B', 'subject_code': 'Chem'},
        {'batch_id': '12B', 'subject_code': 'Bio'},
        {'batch_id': '12B', 'subject_code': 'Comp'},
        {'batch_id': '12B', 'subject_code': 'Math'},
        {'batch_id': '12B', 'subject_code': 'Phy'},
      ],
    );

    expect(choices.map((choice) => choice['suggested_copies']).toList(), [
      1,
      2,
      3,
      2,
      1,
      1,
      2,
      3,
      1,
      1,
      1,
      1,
      2,
    ]);
  });

  test(
    'uses yesterday present subject students plus two when both classes reported',
    () {
      final choices = applyPrintableSubjectCopyCounts(
        batches: [
          {'id': '9B', 'class_level': 9},
          {'id': '9G', 'class_level': 9},
        ],
        students: [
          {
            'id': 'a',
            'batch_id': '9B',
            'stream': ['Bio'],
          },
          {
            'id': 'b',
            'batch_id': '9B',
            'stream': ['Comp'],
          },
          {
            'id': 'c',
            'batch_id': '9G',
            'stream': ['Bio'],
          },
          {
            'id': 'd',
            'batch_id': '9G',
            'stream': ['Bio'],
          },
        ],
        attendance: [
          {'student_id': 'a', 'batch_id': '9B', 'status': 'present'},
          {'student_id': 'b', 'batch_id': '9B', 'status': 'absent'},
          {'student_id': 'c', 'batch_id': '9G', 'status': 'present'},
          {'student_id': 'd', 'batch_id': '9G', 'status': 'absent'},
        ],
        choices: [
          {'batch_id': '9B', 'subject_code': 'Bio'},
          {'batch_id': '9B', 'subject_code': 'Comp'},
        ],
      );
      expect(choices[0]['suggested_copies'], 4);
      expect(choices[1]['suggested_copies'], 2);
    },
  );
}
