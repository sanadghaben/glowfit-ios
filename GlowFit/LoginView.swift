import SwiftUI
import LocalAuthentication

struct LoginView: View {
    @State private var email = ""
    @State private var password = ""
    
    @State private var emailError: String? = nil
    @State private var passwordError: String? = nil
    @State private var generalError: String? = nil
    @State private var isLoading = false
    @State private var isGoogleLoading = false
    @State private var showBiometricOption = false
    
    @AppStorage("isLoggedIn") private var isLoggedIn = false
    
    // For navigation using NavigationStack/NavigationLink
    // Depending on iOS target, we can use NavigationLink directly
    
    var body: some View {
        ZStack {
            AuthBackgroundView()
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Logo Section
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 15/255, green: 12/255, blue: 20/255).opacity(0.9))
                                .frame(width: 90, height: 90)
                                .overlay(
                                    Circle().stroke(AuthColors.primaryPurple.opacity(0.25), lineWidth: 1)
                                )
                                .shadow(color: AuthColors.primaryPurple.opacity(0.15), radius: 20)
                            
                            // Placeholder for Logo
                            Image("GlowFitMark")
                                .resizable().scaledToFit()
                                .frame(width: 64, height: 64)
                        }
                        .padding(.bottom, 4)
                        
                        Text("GlowFit")
                            .font(.custom("Tajawal-Black", size: 28))
                            .fontWeight(.black)
                            .foregroundStyle(
                                LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                        
                        Text(L("login_welcome"))
                            .font(.custom("Tajawal-Light", size: 14))
                            .foregroundColor(AuthColors.textSecondary)
                    }
                    .padding(.bottom, 10)
                    
                    // Apple وGoogle فوق بأزرار كبيرة، والإيميل تحت (التصميم النهائي)
                    VStack(spacing: 12) {
                        BigSocialButton(title: L("login_with_apple"), systemImage: "applelogo", filled: true, action: { loginWithApple() })
                        BigSocialButton(title: L("login_with_google"), text: "G", filled: false, action: { loginWithGoogle() })
                    }

                    HStack {
                        Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                        Text(L("login_or_email"))
                            .font(.custom("Tajawal-Regular", size: 13))
                            .foregroundColor(AuthColors.textSecondary)
                            .padding(.horizontal, 10)
                        Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                    }
                    .padding(.vertical, 6)

                    // Inputs
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("login_email_label"))
                                .font(.custom("Tajawal-Medium", size: 13))
                                .foregroundColor(AuthColors.textSecondary)
                            CustomTextField(icon: "📧", placeholder: "example@email.com", text: $email, keyboardType: .emailAddress, textAlignment: .trailing, errorMessage: emailError)
                        }
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("login_password_label"))
                                .font(.custom("Tajawal-Medium", size: 13))
                                .foregroundColor(AuthColors.textSecondary)
                            CustomTextField(icon: "🔒", placeholder: "••••••••", text: $password, isSecure: true, textAlignment: .trailing, errorMessage: passwordError)
                        }
                    }
                    
                    // Forgot Password & Remember Me
                    HStack {
                        Spacer()
                        
                        NavigationLink(destination: ForgotPasswordView()) {
                            Text(L("login_forgot_password"))
                                .font(.custom("Tajawal-Medium", size: 13))
                                .foregroundColor(AuthColors.lilac)
                                .frame(minHeight: 44)
                        }
                    }
                    .padding(.top, -5)
                    .padding(.bottom, 5)
                    
                    // Login Button
                    ZStack {
                        PrimaryButton(title: isLoading ? "" : L("login_button"), action: {
                            guard !isLoading else { return }
                            withAnimation {
                                if email.isEmpty || !email.contains("@") {
                                    emailError = L("login_error_email")
                                } else {
                                    emailError = nil
                                }

                                if password.isEmpty {
                                    passwordError = L("login_error_password")
                                } else {
                                    passwordError = nil
                                }
                            }

                            guard emailError == nil && passwordError == nil else { return }

                            withAnimation {
                                isLoading = true
                                generalError = nil
                            }

                            GlowFitAPI.signIn(email: email, password: password) { result in
                                withAnimation {
                                    isLoading = false
                                    switch result {
                                    case .success:
                                        BiometricAuth.saveCredentials(email: email, password: password)
                                        isLoggedIn = true
                                    case .failure(let message):
                                        generalError = message
                                    }
                                }
                            }
                        })
                        .disabled(isLoading)

                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                    }

                    if let generalError = generalError {
                        HStack(spacing: 6) {
                            Text("⚠")
                                .font(.system(size: 14))
                            Text(generalError)
                                .font(.custom("Tajawal-Medium", size: 14))
                        }
                        .foregroundColor(Color(red: 248/255, green: 113/255, blue: 113/255))
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                    }
                    
                    // Biometric
                    if showBiometricOption {
                        VStack(spacing: 8) {
                            Button(action: { loginWithBiometrics() }) {
                                Circle()
                                    .stroke(AuthColors.inputBorder, lineWidth: 1)
                                    .background(Circle().fill(AuthColors.inputBackground))
                                    .frame(width: 60, height: 60)
                                    .overlay(
                                        Image(systemName: BiometricAuth.biometryType == .faceID ? "faceid" : "touchid")
                                            .font(.system(size: 26))
                                            .foregroundColor(.white.opacity(0.7))
                                    )
                            }
                            Text(BiometricAuth.biometryType == .faceID ? L("login_face_id") : L("login_touch_id"))
                                .font(.custom("Tajawal-Regular", size: 12))
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .padding(.top, 5)
                    }
                    
                    // Footer
                    HStack(spacing: 4) {
                        Text(L("login_no_account"))
                            .foregroundColor(AuthColors.textSecondary)
                        NavigationLink(destination: SignupView()) {
                            Text(L("login_create_account"))
                                .foregroundColor(AuthColors.primaryPurple)
                                .fontWeight(.bold)
                        }
                    }
                    .font(.custom("Tajawal-Regular", size: 14))
                    .padding(.top, 10)
                }
                .authCardStyle()
                .padding(.vertical, 40)
            }
        }
        .autoLayoutDirection()
        .navigationBarHidden(true)
        .onAppear {
            showBiometricOption = BiometricAuth.isAvailable && BiometricAuth.hasSavedCredentials
        }
    }

    private func loginWithBiometrics() {
        generalError = nil
        BiometricAuth.authenticate { result in
            switch result {
            case .success:
                isLoggedIn = true
            case .failure(let message):
                if !message.isEmpty { generalError = message }
            }
        }
    }

    private func loginWithGoogle() {
        guard !isGoogleLoading else { return }
        isGoogleLoading = true
        generalError = nil
        GoogleAuthManager.signIn { result in
            isGoogleLoading = false
            switch result {
            case .success:
                isLoggedIn = true
            case .failure(let message):
                generalError = message
            }
        }
    }

    private func loginWithApple() {
        generalError = nil
        AppleAuthManager.shared.signIn { result in
            switch result {
            case .success:
                isLoggedIn = true
            case .failure(let message):
                if !message.isEmpty { generalError = message } // فاضية يعني المستخدمة لغت العملية بنفسها
            }
        }
    }
}

struct LoginView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            LoginView()
        }
        .preferredColorScheme(.dark)
    }
}
