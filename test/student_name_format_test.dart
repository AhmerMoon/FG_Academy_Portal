import 'package:academy_portal/utils/student_name_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('student names use consistent title case and spacing', () {
    expect(formatStudentName('  ahmer   moon  '), 'Ahmer Moon');
    expect(formatStudentName('m. shaheer khalid'), 'M. Shaheer Khalid');
    expect(formatStudentName('attique-ur-rehman'), 'Attique-Ur-Rehman');
    expect(formatStudentName('MUHAMMAD bin QASIM'), 'Muhammad Bin Qasim');
  });
}
