import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/fcm.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/tools/html_text.dart';

void main() {
  group('FCMService notification cleaning', () {
    test('removes category prefixes from description', () {
      expect(
        FCMService.cleanNotificationDescription(
          '[Announcement] Fall 2026 Registration starts tomorrow',
        ),
        'Fall 2026 Registration starts tomorrow',
      );
      expect(
        FCMService.cleanNotificationDescription(
          'Announcement: Fall 2026 Registration starts tomorrow',
        ),
        'Fall 2026 Registration starts tomorrow',
      );
      expect(
        FCMService.cleanNotificationDescription(
          'Advising - Phase 1 begins tomorrow',
        ),
        'Phase 1 begins tomorrow',
      );
      expect(
        FCMService.cleanNotificationDescription(
          '[News] Vice Chancellor visits robotics lab',
        ),
        'Vice Chancellor visits robotics lab',
      );
      expect(
        FCMService.cleanNotificationDescription(
          'Exam • Room seating arrangement published',
        ),
        'Room seating arrangement published',
      );
    });

    test('drops standalone category strings', () {
      expect(FCMService.cleanNotificationDescription('Announcement'), isEmpty);
      expect(FCMService.cleanNotificationDescription('News'), isEmpty);
      expect(FCMService.cleanNotificationDescription('Notice'), isEmpty);
      expect(FCMService.cleanNotificationDescription('Advising'), isEmpty);
    });

    test('supports custom category and module parameter', () {
      expect(
        FCMService.cleanNotificationDescription(
          '[Scholarship] Deadline extended',
          category: 'Scholarship',
        ),
        'Deadline extended',
      );
      expect(
        FCMService.cleanNotificationDescription(
          'Internship: Submit your resume by Friday',
          module: 'Internship',
        ),
        'Submit your resume by Friday',
      );
      expect(
        FCMService.cleanNotificationDescription(
          'Scholarship',
          category: 'Scholarship',
        ),
        isEmpty,
      );
    });

    test('keeps words that only start like a category', () {
      for (final text in [
        'Examination rules',
        'Newsletter',
        'Business club',
        'Exam Schedule',
      ]) {
        expect(FCMService.cleanNotificationDescription(text), text);
      }
    });

    test('preserves normal description without category', () {
      expect(
        FCMService.cleanNotificationDescription(
          'Classes will start tomorrow morning at 8:00 AM.',
        ),
        'Classes will start tomorrow morning at 8:00 AM.',
      );
    });
  });

  group('htmlToPlainText', () {
    test('keeps blocks on their own lines and drops tags', () {
      expect(
        htmlToPlainText(
          '<div><p>Dear <strong>student</strong>,</p>\n\n'
          '<p>Pay by\n<em>5 PM</em>.<br/>Thanks</p>'
          '<ul><li>Bank</li><li>bKash</li></ul></div>',
        ),
        'Dear student,\nPay by 5 PM.\nThanks\n• Bank\n• bKash',
      );
    });

    test('keeps table cells apart', () {
      expect(
        htmlToPlainText(
          '<table><tr><th>From</th><th>To</th></tr>'
          '<tr><td>111</td><td>209</td></tr></table>',
        ),
        'From To\n111 209',
      );
    });

    test('drops styles, scripts, comments and the website style wrapper', () {
      expect(
        htmlToPlainText(
          'Before\n<!--/*--><![CDATA[/* ><!--*/\n<!--td {border: 1px solid '
          '#cccccc;}br {mso-data-placement:same-cell;}-->\n\t\n'
          '/*--><!]]>*/\n\n\nAfter',
        ),
        'Before\nAfter',
      );
      expect(
        htmlToPlainText(
          '<style>p{color:red}</style><script>run()</script><!-- x -->Hi',
        ),
        'Hi',
      );
    });

    test('decodes entities once', () {
      expect(
        htmlToPlainText('R&amp;D &quot;Day&quot;&nbsp;&#8211; &amp;lt;b&gt;'),
        'R&D "Day" – &lt;b>',
      );
    });

    test('keeps plain text with angle brackets and ampersands', () {
      const text =
          'CGPA < 2.5 & credits > 30\nI <3 AT&T, List<int>\n'
          'https://a.b/?x=1&copy=2&lt=3';
      expect(htmlToPlainText(text), text);
    });
  });

  group('notification text', () {
    test('push title and body carry no HTML', () {
      expect(
        FCMService.resolveNotificationTitleAndBody(const <String, dynamic>{
          'category': 'News',
          'title': 'News: R&amp;D Day',
          'body': '<p>Starts at 9:00 AM</p>\n\n\n<p>Room 7</p>',
        }),
        ('R&D Day', 'Starts at 9:00 AM\nRoom 7'),
      );
    });

    test('chat and lost and found text stays as written', () {
      for (final type in ['chat_message', 'lost_found']) {
        expect(
          FCMService.resolveNotificationTitleAndBody(<String, dynamic>{
            'type': type,
            'title': 'Study Group',
            'body': 'Use <b>bold</b> &amp; save',
          }),
          ('Study Group', 'Use <b>bold</b> &amp; save'),
        );
      }
    });

    test('Connect titles are decoded and details keep their HTML', () {
      expect(
        RecentConnectNotification.fromJson(const <String, dynamic>{
          'id': 1,
          'title': ' Fees &amp; <b>Dues</b> ',
        }).title,
        'Fees & Dues',
      );
      final detail = ConnectNotificationDetail.fromJson(const <String, dynamic>{
        'title': 'Fees &amp; Dues',
        'details': '<p>Pay</p>',
      });
      expect(detail.title, 'Fees & Dues');
      expect(detail.details, '<p>Pay</p>');
    });
  });

  test('a Connect title stays the same after it is cached', () {
    final item = RecentConnectNotification.fromJson({
      'title': 'HTML &lt;table&gt; workshop &amp; lab',
    });
    expect(item.title, 'HTML <table> workshop & lab');
    expect(RecentConnectNotification.fromJson(item.toJson()).title, item.title);
  });
}
