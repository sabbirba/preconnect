import 'package:preconnect/model/course_marks.dart';

const String _theorySplit =
    'Attendance 5, Quiz 20 best 3 of 4, Assignment 10, Mid 25, Final 40';
const String _labSplit =
    'Attendance 5, Quiz 15 best 3 of 4, Assignment 5, Mid 20, Lab 25, Final 30';

const Map<String, String> kCourseSplits = <String, String>{
  'ANT101':
      'Attendance 5, Participation 5, Quiz 20 best 3 of 4, Assignment 20 of 2, Mid 20, Final 30',
  'CSE110': 'Attendance 5, Quiz 20 best 3 of 4, Mid 20, Lab 25, Final 30',
  'CSE111': 'Quiz 20 best 3 of 4, Mid 25, Lab 25, Final 30',
  'CSE220': 'Quiz 15 best 3 of 4, Mid 25, Lab 25, Final 35',
  'CSE221':
      'Quiz 20 best 3 of 4, Assignment 5, Mid 20, Lab Assignment 5, Lab Quiz 20 best 3 of 4, Final 30',
  'CSE230':
      'Attendance 5, Quiz 20 best 3 of 5, Assignment 10 of 3, Mid 30 from 50, Final 35 from 50, Bonus 6.5',
  'CSE250':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 5, Mid 25, Lab Attendance 2, Lab Performance 5, Lab Report 6 of 2, Lab Test 12 of 2, Final 25',
  'CSE251':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 5, Mid 25, Lab Attendance 2, Lab Performance 4, Lab Report 5 best 2 of 3, Lab Test 14 of 2, Final 25',
  'CSE260':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 5, Mid 25, Lab Task 3, Lab Report 4 of 2, Lab Final 8 from 10, Project 5, Final 30',
  'CSE320':
      'Participation 5, Quiz 15 best 3 of 4, Assignment 10, Mid 30, Final 40',
  'CSE330':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 10, Mid 25, Lab 20, Final 25',
  'CSE331':
      'Attendance 10, Quiz 20 best 2 of 4, Assignment 15, Mid 25, Final 30',
  'CSE340':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 10 of 4, Research Report 5, Mid 25, Final 40',
  'CSE341': 'Participation 5, Quiz 15 best 3 of 4, Mid 25, Lab 25, Final 30',
  'CSE350':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 5, Mid 20, Lab 20, Final 35',
  'CSE360':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 10, Mid 20, Lab 20, Final 30',
  'CSE370':
      'Quiz 10 best 3 of 4, Assignment 5, Mid 20, Lab 15, Project 15, Final 35',
  'CSE421':
      'Attendance 5, Quiz 10 best 3 of 4, Assignment 5, Mid 20, Lab 15, Project 5, Final 40',
  'CSE422': 'Quiz 15 best 3 of 4, Assignment 10, Mid 25, Lab 20, Final 30',
  'CSE423':
      'Attendance 5, Quiz 20 best 3 of 4, Assignment 5, Mid 20, Lab 20, Final 30',
  'CSE460':
      'Attendance 10, Quiz 15 best 3 of 4, Assignment 5, Mid 20, Lab 20, Final 30',
  'CSE461':
      'Participation 5, Quiz 15 best 3 of 4, Assignment 10, Mid 20, Lab 20, Final 30',
  'CSE470':
      'Participation 5, Quiz 25 best 3 of 4, Mid 25, Project 15, Final 30',
  'CSE471':
      'Participation 5, Quiz 10 best 3 of 4, Assignment 10, Mid 25, Project 25, Final 25',
  'ENG111':
      'Attendance 5, Quiz 20 best 3 of 4, Classwork 5, Assignment 10, Presentation 10, Mid 20, Final 30',
  'ENG217':
      'Attendance 5, Quiz 5, Assignment 25 of 2, Mid 20, Performance 15, Final 30',
  'MAT110':
      'Attendance 5, Quiz 20 best 3 of 4, Assignment 15 of 2, Mid 20, Final 40',
  'MAT120':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 10, Mid 20, Lab 20, Final 30',
  'MAT123':
      'Attendance 5, Quiz 20 best 2 of 3, Assignment 10, Mid 30, Final 35',
  'PHY111':
      'Attendance 5, Quiz 15 best 3 of 4, Assignment 15, Mid 20, Lab 10, Final 35',
  'SOC101':
      'Attendance 5, Quiz 20 best 2 of 3, Assignment 20 of 2, Mid 20, Final 35',
};

final RegExp _partPattern = RegExp(
  r'^(.+?) ([\d.]+)(?: best (\d+))?(?: of (\d+))?(?: from (\d+))?$',
);

CourseMarks startingMarks(String code, {required bool hasLab}) => CourseMarks([
  for (final part
      in (kCourseSplits[code] ?? (hasLab ? _labSplit : _theorySplit)).split(
        ', ',
      ))
    if (_partPattern.firstMatch(part) case final match?)
      MarkPart.even(
        match[1]!,
        double.parse(match[2]!),
        best: int.tryParse(match[3] ?? ''),
        count: int.parse(match[4] ?? '1'),
        outOf: double.tryParse(match[5] ?? ''),
      ),
]);
