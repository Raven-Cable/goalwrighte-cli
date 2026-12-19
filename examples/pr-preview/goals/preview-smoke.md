Feature: The pull request's preview is the revision under test
  Run on the preview URL that scripts/deploy.sh printed: pass it as the start URL.
  The page's revision must be the pull request's commit; ask for the commit in the page text.
  Use visible controls only. Do not change any settings.
  Report BLOCKED if the page or the Show greeting button is missing or a visible error appears.
  The caller checks browser errors separately.

  Scenario: The preview shows its revision and the greeting button works
    Given I open the preview URL
    Then the page title reads "Preview smoke page"
    And the page shows "Revision: " followed by the commit under test
    And the greeting "Hello from the preview" is not visible
    When I click "Show greeting" once
    Then the page shows "Hello from the preview"
