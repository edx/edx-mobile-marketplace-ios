//
//  DiscoveryURIDetails.swift
//  Discovery
//
//  Created by SaeedBashir on 12/18/23.
//

import Foundation
import Core

// Define your uri scheme
public enum URIString: String {
    case pathPlaceHolder = "{path_id}"
}

public enum URLParameterKeys: String, RawStringExtractable {
    case pathId = "path_id"
    case courseId = "course_id"
    case emailOptIn = "email_opt_in"
}

public extension String {
    /// `course-v1:Org+Course+Run`, or the older `Org/Course/Run`.
    var isCourseRunKey: Bool {
        [
            #"^course-v1:[^+/\s]+\+[^+/\s]+\+[^+/\s]+$"#,
            #"^[^+/:\s]+/[^+/:\s]+/[^+/:\s]+$"#
        ].contains { range(of: $0, options: .regularExpression) != nil }
    }
}

extension URL {
    /// Percent-decoded `course_id`, e.g. `course-v1:HarvardX+CS50P+2T2026`, if it is a valid course run key.
    var courseRunKey: String? {
        let value = URLComponents(url: self, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == URLParameterKeys.courseId.rawValue })?
            .value
        return value?.isCourseRunKey == true ? value : nil
    }
}

// Define your hosts
public enum WebviewActions: String {
    case courseEnrollment = "enroll"
    case courseDetail = "course_info"
    case enrolledCourseDetail = "enrolled_course_info"
    case enrolledProgramDetail = "enrolled_program_info"
    case programDetail = "program_info"
    case courseProgram = "course"
}
