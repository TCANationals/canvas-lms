# frozen_string_literal: true

# Run with rails runner on isolated test installations, first with `seed`,
# then with `verify` on a different database and restored attachment tree.
abort "Only disposable test installations are supported" unless Rails.env.test? && Attachment.file_store_config["storage"] == "local"
mode, evidence = ARGV
abort "usage: recovery_check.rb seed|verify EVIDENCE" unless %w[seed verify].include?(mode) && evidence.present?

payload = "ContestHub recovery fixture\n"
if mode == "seed"
  abort "Expected an empty test database" if Course.exists? || User.exists? || File.exist?(evidence)

  account = Account.default(force_create: true)
  Account.site_admin(force_create: true)
  teacher = User.create!(name: "Recovery judge")
  student = User.create!(name: "Recovery participant")
  template = account.courses.create!(name: "Template", sis_source_id: "restore-template")
  course = account.courses.create!(name: "Contest", sis_source_id: "restore-contest")
  course.enroll_teacher(teacher, enrollment_state: "active")
  course.enroll_student(student, enrollment_state: "active")
  course.offer!
  assignment = course.assignments.create!(title: "Recovery upload", submission_types: "online_upload", points_possible: 5)
  rubric = course.rubrics.create!(title: "Recovery rubric", points_possible: 5, data: [
    { id: "criterion", description: "Accuracy", points: 5, ratings: [
      { id: "yes", description: "Complete", points: 5, criterion_id: "criterion" },
      { id: "no", description: "Incomplete", points: 0, criterion_id: "criterion" }
    ] }
  ])
  rubric.associate_with(assignment, course, purpose: "grading", current_user: teacher)
  file = student.attachments.create!(context: student, filename: "response.txt", uploaded_data: StringIO.new(payload))
  submission = assignment.submit_homework(student, submission_type: "online_upload", attachments: [file])
  assignment.grade_student(student, score: 4, grader: teacher)
  File.open(evidence, "wx", 0o600) do |f|
    f.write(JSON.generate([template, course, teacher, student, assignment, rubric, submission, file].map(&:id)))
  end
end

template_id, course_id, judge_id, user_id, assignment_id, rubric_id, submission_id, file_id = JSON.parse(File.read(evidence))
abort "Template identity changed" unless Course.find(template_id).sis_source_id == "restore-template"
course = Course.find(course_id)
abort "Course identity changed" unless course.sis_source_id == "restore-contest"
abort "Roster changed" unless course.teachers.find(judge_id).name == "Recovery judge" && course.students.find(user_id).name == "Recovery participant"
assignment = course.assignments.find(assignment_id)
rubric = assignment.rubric
abort "Rubric changed" unless rubric.id == rubric_id && rubric.data.first[:description] == "Accuracy"
submission = assignment.submissions.find(submission_id)
abort "Grade changed" unless submission.user_id == user_id && submission.score == 4 && submission.grader_id == judge_id
file = submission.attachments.sole
abort "File association changed" unless file.id == file_id && file.filename == "response.txt"
bytes = +""
file.open { |chunk| bytes << chunk }
abort "File bytes changed" unless bytes == payload
puts "Verified template, course, roster, rubric, grade, submission and attachment"
